import AppKit
import Foundation
import XCTest

@testable import BobMacCapture
@testable import CaptureCore
@testable import RefsCore

/// Change Parent panel tests: capability-gated menu and chord, cached
/// target publication, debounced latest-wins previews, the serialized
/// mutation lane, refresh and reselection, and the ⌘Z move-back offer.
/// The fake fetcher stands in for Bob; subprocess coverage stays in
/// `Tests/Fixtures/refs-reparent-README.md` and macOS CI.
@MainActor
final class RefsReparentPanelTests: XCTestCase {
    private static let notePath = "ref/papers/reparent_me.md"
    private static let vaultName = "reparent-panel-test"

    // MARK: - Harness

    @MainActor
    private final class Harness {
        let library: RefsLibrary
        let model: RefsPanelModel
        let fetcher: FakeRefsFetcher
        let vault: URL

        init(library: RefsLibrary, model: RefsPanelModel, fetcher: FakeRefsFetcher, vault: URL) {
            self.library = library
            self.model = model
            self.fetcher = fetcher
            self.vault = vault
        }

        func waitForSnapshot(ids: Set<String>) async {
            let deadline = Date().addingTimeInterval(15)
            while Date() < deadline {
                if library.hasSnapshot, library.lastSuccessAt != nil,
                    Set(library.items.map(\.id)) == ids
                {
                    return
                }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            XCTFail("snapshot not ready before timeout")
        }

        func waitForModel(
            _ condition: @MainActor (RefsPanelModel) -> Bool,
            label: String = "model condition",
            file: StaticString = #filePath,
            line: UInt = #line
        ) async {
            let deadline = Date().addingTimeInterval(5)
            while Date() < deadline {
                if condition(model) {
                    return
                }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            XCTFail("\(label) not met before timeout", file: file, line: line)
        }
    }

    private func makeHarness(targets: [CaptureTarget]? = nil) throws -> Harness {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let vault = root.appendingPathComponent(Self.vaultName)
        try FileManager.default.createDirectory(
            at: vault.appendingPathComponent("ref/papers"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: vault.appendingPathComponent("lib"),
            withIntermediateDirectories: true
        )
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [
                RefRecord(
                    path: Self.notePath,
                    link: "[[ref/papers/reparent_me]]",
                    title: "Reparent me",
                    refType: "papers",
                    status: "ready",
                    readingState: "queued",
                    parent: "[[areas/alpha]]",
                    sourcePDF: "lib/papers/reparent_me.pdf"
                )
            ]
        )
        let library = RefsLibrary(
            fetcher: fetcher,
            snapshotStore: RefsSnapshotStore(
                fileURL: root.appendingPathComponent("refs-snapshot.json")
            ),
            openLogStore: RefsOpenLogStore(
                fileURL: root.appendingPathComponent("refs-open-log.json")
            ),
            newMarkStore: RefsNewMarkStore(
                fileURL: root.appendingPathComponent("refs-new-marks.json")
            ),
            vaultRoot: { vault },
            fileExists: { _ in true },
            spotlight: FakeSpotlight(),
            now: { Date() }
        )
        let model = RefsPanelModel(
            library: library,
            opener: FakeOpener(),
            highlights: FakeLocator(appURL: nil),
            pasteboard: FakePasteboard(),
            now: { Date() }
        )
        model.reparentPreviewDebounce = {}
        let harness = Harness(library: library, model: model, fetcher: fetcher, vault: vault)
        library.refresh(reason: .manual)
        if let targets {
            model.updateReparentTargets(Self.snapshot(targets: targets))
        }
        return harness
    }

    // MARK: - Fixtures

    private nonisolated static func snapshot(targets: [CaptureTarget]) -> CaptureTargetsSnapshot {
        CaptureTargetsSnapshot(
            targets: CaptureTargetsResponse(
                ok: true, bobDirectory: "/vault", targets: targets),
            refreshedAt: Date(),
            stale: false,
            errorDescription: nil
        )
    }

    private nonisolated static func target(
        route: String, kind: String, parent: String? = nil
    ) -> CaptureTarget {
        CaptureTarget(
            route: route,
            name: route,
            label: route,
            kind: kind,
            relativePath: "\(route).md",
            parent: parent
        )
    }

    private nonisolated static func cachedTargets() -> [CaptureTarget] {
        [
            target(route: "mac_inbox", kind: "inbox"),
            target(route: "areas/alpha", kind: "area"),
            target(route: "areas/beta", kind: "area"),
            target(route: "areas/alpha/deep", kind: "project", parent: "areas/alpha"),
        ]
    }

    private nonisolated static func previewResponse(
        notePath: String, route: String
    ) -> RefsReparentResponse {
        RefsReparentResponse(
            schemaVersion: 1,
            ok: true,
            mode: "dry_run",
            changed: true,
            references: [
                RefsReparentReference(
                    requested: notePath,
                    path: notePath,
                    title: "Reparent me",
                    outcome: "moved",
                    ownership: "live_task",
                    from: RefsReparentParent(route: "areas/alpha", kind: "area"),
                    to: RefsReparentParent(route: route, kind: "project"),
                    task: RefsReparentTask(from: "areas/alpha", to: route),
                    note: RefsReparentNote(path: notePath)
                )
            ]
        )
    }

    private nonisolated static func appliedResponse(
        notePath: String, route: String, vault: String, from: String = "areas/alpha"
    ) -> RefsReparentResponse {
        RefsReparentResponse(
            schemaVersion: 1,
            ok: true,
            mode: "offline",
            changed: true,
            applied: true,
            committed: true,
            references: [
                RefsReparentReference(
                    requested: notePath,
                    path: notePath,
                    title: "Reparent me",
                    outcome: "moved",
                    ownership: "live_task",
                    from: RefsReparentParent(route: from, kind: "area"),
                    to: RefsReparentParent(route: route, kind: "project"),
                    task: RefsReparentTask(from: from, to: route),
                    note: RefsReparentNote(path: notePath),
                    undo: RefsReparentUndo(
                        label: "move back",
                        argv: [
                            "bob", "ref", "reparent", "-b", vault, "-r", "ref",
                            "--", notePath, from,
                        ]
                    )
                )
            ],
            appliedPaths: [notePath]
        )
    }

    private nonisolated static func repairedResponse(notePath: String, route: String) -> RefsReparentResponse {
        RefsReparentResponse(
            schemaVersion: 1,
            ok: true,
            mode: "offline",
            changed: false,
            applied: true,
            committed: true,
            references: [
                RefsReparentReference(
                    requested: notePath,
                    path: notePath,
                    title: "Reparent me",
                    outcome: "repaired",
                    ownership: "frontmatter_owned",
                    from: RefsReparentParent(route: route, kind: "area"),
                    to: RefsReparentParent(route: route, kind: "area"),
                    note: RefsReparentNote(path: notePath)
                )
            ],
            appliedPaths: [notePath]
        )
    }

    private nonisolated static func refusedPreview(notePath: String) -> RefsReparentResponse {
        RefsReparentResponse(
            schemaVersion: 1,
            ok: false,
            mode: "dry_run",
            references: [],
            error: RefsReparentFailure(
                code: "ambiguous_parent",
                message: "Bob needs a more specific destination.",
                hint: "Type more of the name."
            )
        )
    }

    private nonisolated static func partialApply(notePath: String, route: String) -> RefsReparentResponse {
        RefsReparentResponse(
            schemaVersion: 1,
            ok: false,
            mode: "offline",
            changed: true,
            applied: true,
            committed: true,
            references: [
                RefsReparentReference(
                    requested: notePath,
                    path: notePath,
                    title: "Reparent me",
                    outcome: "moved",
                    ownership: "live_task",
                    from: RefsReparentParent(route: "areas/alpha", kind: "area"),
                    to: RefsReparentParent(route: route, kind: "project"),
                    note: RefsReparentNote(path: notePath)
                )
            ],
            error: RefsReparentFailure(
                code: "sync_conflict",
                message: "Bob applied the move but sync reported a conflict."
            ),
            appliedPaths: [notePath]
        )
    }

    private nonisolated static func movedBackResponse(notePath: String, route: String) -> RefsReparentResponse {
        RefsReparentResponse(
            schemaVersion: 1,
            ok: true,
            mode: "offline",
            changed: true,
            applied: true,
            committed: true,
            references: [
                RefsReparentReference(
                    requested: notePath,
                    path: notePath,
                    title: "Reparent me",
                    outcome: "moved",
                    ownership: "live_task",
                    from: RefsReparentParent(route: "areas/beta", kind: "area"),
                    to: RefsReparentParent(route: route, kind: "area"),
                    note: RefsReparentNote(path: notePath)
                )
            ],
            appliedPaths: [notePath]
        )
    }

    private func support(_ harness: Harness) async {
        harness.fetcher.reparentCapabilityValue = .supported
        harness.model.updateRefsConfiguration()
        await harness.waitForModel { $0.reparentCapability == .supported }
        // updateRefsConfiguration drops the shared target cache (mirroring
        // AppDelegate's vault re-point). Re-publish the cached snapshot so
        // card opens see targets, just as the next target-cache refresh
        // would in production. Tests needing a missing snapshot use
        // supportWithoutTargets instead.
        harness.model.updateReparentTargets(Self.snapshot(targets: Self.cachedTargets()))
    }

    private func supportWithoutTargets(_ harness: Harness) async {
        harness.fetcher.reparentCapabilityValue = .supported
        harness.model.updateRefsConfiguration()
        await harness.waitForModel { $0.reparentCapability == .supported }
    }

    // MARK: - Capability, menu, and chord

    func testChangeParentHiddenWhenCapabilityUnsupported() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        XCTAssertEqual(harness.model.reparentCapability, .unknown)
        harness.model.openChangeParentCard()
        XCTAssertNil(harness.model.reparentCard)
        XCTAssertTrue(harness.model.perform(.showChangeParentCard))
        XCTAssertNil(harness.model.reparentCard)
        let middle = try XCTUnwrap(harness.model.actionsSections().dropFirst().first)
        XCTAssertFalse(middle.contains(.changeParent))
        XCTAssertEqual(middle.prefix(3), [.copy, .rename, .linkToday])
        XCTAssertEqual(RefsAction.changeParent.title, "Change Parent…")
        XCTAssertEqual(RefsAction.changeParent.keyEquivalent, "m")
        XCTAssertEqual(
            RefsAction.changeParent.keyEquivalentModifierMask, [.command, .shift])
    }

    func testSupportedCapabilityShowsMenuBetweenRenameAndLinkToToday() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        let middle = try XCTUnwrap(harness.model.actionsSections().dropFirst().first)
        XCTAssertEqual(middle.prefix(4), [.copy, .rename, .changeParent, .linkToday])
    }

    // MARK: - Card open and target publication

    func testOpenFeedsCachedTargetsInHierarchyOrder() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/alpha/deep")
        harness.model.openChangeParentCard()
        XCTAssertNotNil(harness.model.reparentCard)
        await harness.waitForModel { $0.reparentCard?.previewState == .settled }
        XCTAssertEqual(
            harness.model.reparentCard?.visibleTargets.map(\.route),
            ["areas/alpha/deep", "mac_inbox", "areas/alpha", "areas/beta"]
        )
        XCTAssertEqual(harness.model.reparentCard?.selectedRoute, "areas/alpha/deep")
        XCTAssertEqual(
            harness.fetcher.reparentCalls.map(\.dryRun), [true]
        )
        XCTAssertEqual(harness.fetcher.reparentCalls.first?.route, "areas/alpha/deep")
    }

    func testCardOpenRequestsOneRefreshWhenSnapshotMissing() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot(ids: [Self.notePath])
        await supportWithoutTargets(harness)
        var refreshes = 0
        harness.model.requestTargetRefresh = { refreshes += 1 }
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/alpha/deep")
        harness.model.openChangeParentCard()
        XCTAssertEqual(refreshes, 1)
        harness.model.updateReparentTargets(Self.snapshot(targets: Self.cachedTargets()))
        XCTAssertEqual(refreshes, 1)
    }

    func testConfigurationChangeClearsReparentState() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/alpha/deep")
        harness.model.openChangeParentCard()
        await harness.waitForModel { $0.reparentCard?.previewState == .settled }
        let calls = harness.fetcher.reparentCapabilityCalls
        harness.model.updateRefsConfiguration()
        XCTAssertNil(harness.model.reparentCard)
        XCTAssertNil(harness.model.reparentTargetSnapshot)
        XCTAssertNil(harness.model.moveBackOffer)
        XCTAssertNil(harness.model.reparentStatus)
        await harness.waitForModel { $0.reparentCapability == .supported }
        XCTAssertGreaterThan(harness.fetcher.reparentCapabilityCalls, calls)
    }

    // MARK: - Previews

    func testQueryEditRunsLocalRankingWithFreshPreview() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/alpha/deep")
        harness.model.openChangeParentCard()
        await harness.waitForModel { $0.reparentCard?.previewState == .settled }
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/beta")
        harness.model.editReparentQuery("beta")
        await harness.waitForModel {
            $0.reparentCard?.previewState == .settled
                && $0.reparentCard?.selectedRoute == "areas/beta"
        }
        XCTAssertEqual(harness.fetcher.reparentCalls.count, 2)
        XCTAssertTrue(harness.fetcher.reparentCalls.allSatisfy(\.dryRun))
        XCTAssertEqual(harness.model.reparentCard?.visibleTargets.map(\.route), ["areas/beta"])
    }

    func testLatestPreviewWinsSlowRace() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        nonisolated(unsafe) var calls = 0
        harness.fetcher.reparentHandler = { notePath, route, _ in
            calls += 1
            if calls == 1 {
                try await Task.sleep(nanoseconds: 300_000_000)
            }
            return Self.previewResponse(notePath: notePath, route: route)
        }
        harness.model.openChangeParentCard()
        // The first dry run is still in flight; reselecting now must not
        // kill it, and its late report must not clobber the latest pick.
        await harness.waitForModel(
            { _ in harness.fetcher.reparentCalls.count >= 1 },
            label: "first preview in flight"
        )
        harness.model.selectReparentRow(3)
        await harness.waitForModel { $0.reparentCard?.canApply == true }
        XCTAssertEqual(harness.fetcher.reparentCalls.count, 2)
        XCTAssertEqual(harness.model.reparentCard?.selectedRoute, "areas/beta")
    }

    func testRefusalStaysOpenWithoutSubmittingWrites() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.fetcher.reparentResponse = Self.refusedPreview(notePath: Self.notePath)
        harness.model.openChangeParentCard()
        await harness.waitForModel {
            if case .refused = $0.reparentCard?.previewState { return true }
            return false
        }
        // Return on a refusal never authorizes a write and never retries
        // on its own; the card stays reviewable.
        harness.model.handleReparentCardKey(.submit)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(harness.fetcher.reparentCalls.count, 1)
        XCTAssertNotNil(harness.model.reparentCard)
        XCTAssertTrue(harness.model.reparentCard?.canApply == false)
        if case .refused = harness.model.reparentCard?.previewState {
        } else {
            XCTFail("expected the refusal to stay visible")
        }
    }

    // MARK: - Apply and move-back

    func testDuplicateReturnProducesSingleApply() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/alpha/deep")
        harness.model.openChangeParentCard()
        await harness.waitForModel { $0.reparentCard?.canApply == true }
        harness.fetcher.reparentResponse = Self.appliedResponse(
            notePath: Self.notePath, route: "areas/alpha/deep",
            vault: harness.vault.path
        )
        harness.model.handleReparentCardKey(.submit)
        harness.model.handleReparentCardKey(.submit)
        await harness.waitForModel { $0.reparentCard == nil }
        XCTAssertEqual(harness.fetcher.reparentCalls.filter { !$0.dryRun }.count, 1)
    }

    func testSuccessfulMoveOffersMoveBack() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.model.panelIsVisible = { true }
        var toasts: [(String, String?, Bool)] = []
        harness.model.reparentCompletion = { toasts.append(($0, $1, $2)) }
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/beta")
        harness.model.openChangeParentCard()
        harness.model.selectReparentRow(3)
        await harness.waitForModel { $0.reparentCard?.canApply == true }
        harness.fetcher.reparentResponse = Self.appliedResponse(
            notePath: Self.notePath, route: "areas/beta", vault: harness.vault.path
        )
        let selectedBefore = harness.model.selectedID
        harness.model.handleReparentCardKey(.submit)
        await harness.waitForModel { $0.moveBackOffer != nil }
        XCTAssertEqual(harness.model.selectedID, selectedBefore)
        XCTAssertEqual(
            harness.model.reparentStatus, "Now lives under areas/beta · ⌘Z move back")
        XCTAssertTrue(harness.model.moveBackOfferAvailable)
        XCTAssertEqual(toasts.count, 1)
        XCTAssertEqual(toasts.first?.0, "Now lives under areas/beta · ⌘Z move back")
        XCTAssertEqual(toasts.first?.2, true)
        harness.fetcher.moveBackResponse = Self.movedBackResponse(
            notePath: Self.notePath, route: "areas/alpha")
        harness.model.triggerMoveBack()
        await harness.waitForModel {
            $0.moveBackOffer?.phase == .completed
        }
        XCTAssertEqual(harness.fetcher.moveBackCommands.count, 1)
        XCTAssertEqual(
            harness.fetcher.moveBackCommands.first,
            [
                "ref", "reparent", "-o", "-f", "json", "-b", harness.vault.path,
                "-r", "ref", "--", Self.notePath, "areas/alpha",
            ]
        )
        XCTAssertEqual(harness.model.reparentFooterStatus, "Moved back under areas/alpha")
        XCTAssertFalse(harness.model.moveBackOfferAvailable)
    }

    func testTriggerMoveBackNeedsAnOfferAndNoOpenCard() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.model.triggerMoveBack()
        XCTAssertTrue(harness.fetcher.moveBackCommands.isEmpty)
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/alpha/deep")
        harness.model.openChangeParentCard()
        await harness.waitForModel { $0.reparentCard?.previewState == .settled }
        harness.model.triggerMoveBack()
        XCTAssertTrue(harness.fetcher.moveBackCommands.isEmpty)
    }

    func testRepairOutcomeHasNoMoveBack() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/alpha")
        harness.model.openChangeParentCard()
        harness.model.selectReparentRow(2)
        await harness.waitForModel { $0.reparentCard?.canApply == true }
        harness.fetcher.reparentResponse = Self.repairedResponse(
            notePath: Self.notePath, route: "areas/alpha")
        harness.model.handleReparentCardKey(.submit)
        await harness.waitForModel { $0.reparentStatus != nil }
        XCTAssertNil(harness.model.moveBackOffer)
        XCTAssertTrue(
            harness.model.reparentStatus?.contains("repaired its parent link") == true)
        XCTAssertFalse(harness.model.moveBackOfferAvailable)
        harness.model.triggerMoveBack()
        XCTAssertTrue(harness.fetcher.moveBackCommands.isEmpty)
    }

    func testEscapeDismissesMoveBackOffer() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/beta")
        harness.model.openChangeParentCard()
        harness.model.selectReparentRow(3)
        await harness.waitForModel { $0.reparentCard?.canApply == true }
        harness.fetcher.reparentResponse = Self.appliedResponse(
            notePath: Self.notePath, route: "areas/beta", vault: harness.vault.path
        )
        harness.model.handleReparentCardKey(.submit)
        await harness.waitForModel { $0.moveBackOffer != nil }
        XCTAssertTrue(harness.model.perform(.escape))
        XCTAssertNil(harness.model.moveBackOffer)
        XCTAssertNil(harness.model.reparentStatus)
    }

    func testPartialApplyRefreshesWithoutAutoRetry() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/beta")
        harness.model.openChangeParentCard()
        harness.model.selectReparentRow(3)
        await harness.waitForModel { $0.reparentCard?.canApply == true }
        let generation = harness.library.snapshotRefreshGeneration
        harness.fetcher.reparentResponse = Self.partialApply(
            notePath: Self.notePath, route: "areas/beta")
        harness.model.handleReparentCardKey(.submit)
        await harness.waitForModel { $0.reparentCard?.isFailed == true }
        await harness.waitForModel { _ in
            harness.library.snapshotRefreshGeneration > generation
        }
        XCTAssertEqual(harness.fetcher.reparentCalls.filter { !$0.dryRun }.count, 1)
    }

    func testTransportFailureKeepsCardOpenForRetry() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/beta")
        harness.model.openChangeParentCard()
        harness.model.selectReparentRow(3)
        await harness.waitForModel { $0.reparentCard?.canApply == true }
        struct Boom: Error {}
        harness.fetcher.reparentError = Boom()
        harness.model.handleReparentCardKey(.submit)
        await harness.waitForModel { $0.reparentCard?.isFailed == true }
        XCTAssertEqual(harness.fetcher.reparentCalls.filter { !$0.dryRun }.count, 1)
    }

    func testHiddenFailureReplaysOnReturn() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.model.panelIsVisible = { false }
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/beta")
        harness.model.openChangeParentCard()
        harness.model.selectReparentRow(3)
        await harness.waitForModel { $0.reparentCard?.canApply == true }
        struct Boom: Error {}
        harness.fetcher.reparentError = Boom()
        harness.model.handleReparentCardKey(.submit)
        await harness.waitForModel { $0.reparentCard?.isFailed == true }
        let generation = harness.model.reparentCardGeneration
        harness.model.prepareForPresentation()
        XCTAssertEqual(harness.model.reparentCard?.isFailed, true)
        XCTAssertGreaterThan(harness.model.reparentCardGeneration, generation)
    }

    func testMoveBackFailureStaysVisibleAndRetries() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.model.panelIsVisible = { true }
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/beta")
        harness.model.openChangeParentCard()
        harness.model.selectReparentRow(3)
        await harness.waitForModel { $0.reparentCard?.canApply == true }
        harness.fetcher.reparentResponse = Self.appliedResponse(
            notePath: Self.notePath, route: "areas/beta", vault: harness.vault.path
        )
        harness.model.handleReparentCardKey(.submit)
        await harness.waitForModel { $0.moveBackOffer != nil }
        harness.fetcher.moveBackError = ReparentTestError.boom
        harness.model.triggerMoveBack()
        await harness.waitForModel {
            if case .failed = $0.moveBackOffer?.phase { return true }
            return false
        }
        XCTAssertTrue(
            harness.model.reparentFooterStatus?.contains("Move back failed") == true)
        XCTAssertNotNil(harness.model.banner)
        XCTAssertTrue(harness.model.moveBackOfferAvailable)
        harness.fetcher.moveBackError = nil
        harness.fetcher.moveBackResponse = Self.movedBackResponse(
            notePath: Self.notePath, route: "areas/alpha")
        harness.model.triggerMoveBack()
        await harness.waitForModel { $0.moveBackOffer?.phase == .completed }
        XCTAssertEqual(harness.fetcher.moveBackCommands.count, 2)
    }

    func testScanBusyBlocksApply() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        harness.fetcher.scanError = ReparentTestError.boom
        XCTAssertTrue(harness.library.scan())
        do {
            _ = try await harness.library.reparentApply(
                notePath: Self.notePath, route: "areas/beta")
            XCTFail("expected a busy error while a scan runs")
        } catch RefsLibraryError.busy {
        } catch {
            XCTFail("expected a busy error, got \(error)")
        }
    }

    // MARK: - Ownership, scope, offers, preview, scans

    private func applySuccessfulMove(_ harness: Harness) async {
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/beta")
        harness.model.openChangeParentCard()
        harness.model.selectReparentRow(3)
        await harness.waitForModel { $0.reparentCard?.canApply == true }
        harness.fetcher.reparentResponse = Self.appliedResponse(
            notePath: Self.notePath, route: "areas/beta", vault: harness.vault.path
        )
        harness.model.handleReparentCardKey(.submit)
        await harness.waitForModel { $0.moveBackOffer != nil }
    }

    func testEscapeDuringRunningMoveBackIsConsumed() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        await applySuccessfulMove(harness)
        harness.fetcher.moveBackDelayNanoseconds = 200_000_000
        harness.fetcher.moveBackResponse = Self.movedBackResponse(
            notePath: Self.notePath, route: "areas/alpha")
        harness.model.triggerMoveBack()
        await harness.waitForModel { $0.isMoveBackRunning }
        XCTAssertTrue(harness.model.perform(.escape))
        XCTAssertTrue(harness.model.isMoveBackRunning)
        XCTAssertNotNil(harness.model.moveBackOffer)
        await harness.waitForModel { $0.moveBackOffer?.phase == .completed }
    }

    func testMoveBackBlocksLinkRenameCopyAndDuplicateUndo() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        await applySuccessfulMove(harness)
        harness.fetcher.moveBackDelayNanoseconds = 250_000_000
        harness.fetcher.moveBackResponse = Self.movedBackResponse(
            notePath: Self.notePath, route: "areas/alpha")
        harness.model.triggerMoveBack()
        await harness.waitForModel { $0.isMoveBackRunning }
        harness.model.triggerMoveBack()
        harness.model.openTodayLinkCard()
        harness.model.openRenameCard()
        harness.model.openCopyCard()
        XCTAssertNil(harness.model.todayLinkCard)
        XCTAssertNil(harness.model.renameCard)
        XCTAssertNil(harness.model.copyCard)
        XCTAssertTrue(harness.model.perform(.showTodayLinkCard))
        XCTAssertNil(harness.model.todayLinkCard)
        await harness.waitForModel { $0.moveBackOffer?.phase == .completed }
        XCTAssertEqual(harness.fetcher.moveBackCommands.count, 1)
    }

    func testHiddenMoveCompletionReplaysOnReturn() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.model.panelIsVisible = { false }
        var toasts: [(String, String?, Bool)] = []
        harness.model.reparentCompletion = { toasts.append(($0, $1, $2)) }
        await applySuccessfulMove(harness)
        XCTAssertTrue(toasts.isEmpty)
        XCTAssertNotNil(harness.model.moveBackOffer)
        harness.model.panelIsVisible = { true }
        harness.model.prepareForPresentation()
        XCTAssertEqual(toasts.count, 1)
        XCTAssertEqual(toasts.first?.2, true)
    }

    func testConfigurationChangeDuringApplyWaitsThenDropsOffer() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.fetcher.executableIdentity = "/old/bob"
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/beta")
        harness.model.openChangeParentCard()
        harness.model.selectReparentRow(3)
        await harness.waitForModel { $0.reparentCard?.canApply == true }
        harness.fetcher.reparentDelayNanoseconds = 200_000_000
        harness.fetcher.reparentResponse = Self.appliedResponse(
            notePath: Self.notePath, route: "areas/beta", vault: harness.vault.path
        )
        let probes = harness.fetcher.reparentCapabilityCalls
        harness.model.handleReparentCardKey(.submit)
        await harness.waitForModel { $0.isReparenting }
        harness.fetcher.executableIdentity = "/new/bob"
        harness.model.updateRefsConfiguration()
        XCTAssertEqual(harness.fetcher.reparentCapabilityCalls, probes)
        XCTAssertTrue(harness.model.isReparenting)
        await harness.waitForModel { !$0.isReparenting }
        await harness.waitForModel { $0.reparentCapability == .supported }
        XCTAssertNil(harness.model.moveBackOffer)
        XCTAssertGreaterThan(harness.fetcher.reparentCapabilityCalls, probes)
    }

    func testSuccessfulRenameRetiresMoveBackOffer() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        await applySuccessfulMove(harness)
        let destination = "ref/papers/reparent_me_renamed.md"
        harness.fetcher.renameResponse = RefsRenameResponse(
            schemaVersion: 1,
            ok: true,
            from: RefsRenameLocation(path: Self.notePath, stem: "reparent_me"),
            to: RefsRenameLocation(path: destination, stem: "reparent_me_renamed"),
            outcome: "renamed",
            changed: true
        )
        harness.fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [
                RefRecord(
                    path: destination,
                    link: "[[ref/papers/reparent_me_renamed]]",
                    title: "Reparent me",
                    refType: "papers",
                    status: "ready",
                    readingState: "queued"
                )
            ]
        )
        harness.model.openRenameCard()
        harness.model.handleRenameCardKey(.submit)
        await harness.waitForModel { $0.renameCard == nil }
        XCTAssertNil(harness.model.moveBackOffer)
    }

    func testRemovedReferenceRetiresMoveBackOffer() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        await applySuccessfulMove(harness)
        harness.fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [
                RefRecord(
                    path: "ref/papers/other.md",
                    link: "[[ref/papers/other]]",
                    title: "Other",
                    refType: "papers",
                    status: "ready",
                    readingState: "queued"
                )
            ]
        )
        harness.library.refresh(reason: .manual)
        await harness.waitForModel { $0.moveBackOffer == nil }
    }

    func testPartialApplyRetiresPreviousMoveBackOffer() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        await applySuccessfulMove(harness)
        XCTAssertNotNil(harness.model.moveBackOffer)
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/alpha/deep")
        harness.model.openChangeParentCard()
        await harness.waitForModel { $0.reparentCard?.canApply == true }
        harness.fetcher.reparentResponse = Self.partialApply(
            notePath: Self.notePath, route: "areas/alpha/deep")
        harness.model.handleReparentCardKey(.submit)
        await harness.waitForModel { $0.reparentCard?.isFailed == true }
        XCTAssertNil(harness.model.moveBackOffer)
    }

    func testHiddenTimeoutRefreshesWithoutRetry() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.model.panelIsVisible = { false }
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/beta")
        harness.model.openChangeParentCard()
        harness.model.selectReparentRow(3)
        await harness.waitForModel { $0.reparentCard?.canApply == true }
        let generation = harness.library.snapshotRefreshGeneration
        harness.fetcher.reparentError = BobClientError.timedOut(
            command: ["bob", "ref", "reparent"], seconds: 120)
        harness.model.handleReparentCardKey(.submit)
        await harness.waitForModel { $0.reparentCard?.isFailed == true }
        await harness.waitForModel { _ in
            harness.library.snapshotRefreshGeneration > generation
        }
        XCTAssertEqual(harness.fetcher.reparentCalls.filter { !$0.dryRun }.count, 1)
    }

    func testMismatchedDestinationDoesNotAuthorizeReturn() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/beta")
        harness.model.openChangeParentCard()
        await harness.waitForModel {
            $0.reparentCard?.previewState != .pending
                && $0.reparentCard?.previewState != .idle
        }
        XCTAssertEqual(harness.model.reparentCard?.selectedRoute, "areas/alpha/deep")
        XCTAssertFalse(harness.model.reparentCard?.canApply == true)
        harness.model.handleReparentCardKey(.submit)
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertTrue(harness.fetcher.reparentCalls.allSatisfy(\.dryRun))
    }

    func testPreviewWorkerOwnershipSurvivesDismissAndReopen() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        nonisolated(unsafe) var debounceStarts = 0
        nonisolated(unsafe) var resumeFirst: (@Sendable () -> Void)?
        nonisolated(unsafe) var resumeSecond: (@Sendable () -> Void)?
        harness.model.reparentPreviewDebounce = {
            // Serialize the opener counter on MainActor so the first
            // worker is the cancelled continuation and the replacement
            // stays parked across the ownership poll.
            let start = await MainActor.run { () -> Int in
                debounceStarts += 1
                return debounceStarts
            }
            if start == 1 {
                // Stay suspended across cancel so the old worker can
                // resume after a replacement is installed.
                await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                    resumeFirst = { cont.resume() }
                }
                try Task.checkCancellation()
            } else {
                // Park the replacement: a 150 ms sleep can finish on CI
                // during the poll and look like a dropped handle.
                await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                    resumeSecond = { cont.resume() }
                }
                try Task.checkCancellation()
            }
        }
        defer {
            let first = resumeFirst
            resumeFirst = nil
            first?()
            let second = resumeSecond
            resumeSecond = nil
            second?()
        }
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/alpha/deep")
        harness.model.openChangeParentCard()
        await harness.waitForModel { _ in debounceStarts >= 1 && resumeFirst != nil }
        XCTAssertTrue(harness.model.reparentPreviewTaskIsActive)
        XCTAssertTrue(harness.model.perform(.escape))
        harness.model.openChangeParentCard()
        await harness.waitForModel { _ in debounceStarts >= 2 && resumeSecond != nil }
        XCTAssertTrue(harness.model.reparentPreviewTaskIsActive)
        let first = resumeFirst
        resumeFirst = nil
        first?()
        for _ in 0..<8 {
            try? await Task.sleep(nanoseconds: 10_000_000)
            XCTAssertTrue(
                harness.model.reparentPreviewTaskIsActive,
                "replacement preview worker was dropped")
        }
        let second = resumeSecond
        resumeSecond = nil
        second?()
        await harness.waitForModel { $0.reparentCard?.previewState == .settled }
        XCTAssertTrue(harness.model.reparentCard?.canApply == true)
    }

    func testQWithoutFilterFocusDismissesChangeParent() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/alpha/deep")
        harness.model.openChangeParentCard()
        XCTAssertNotNil(harness.model.reparentCard)
        let controller = RefsPanelController(model: harness.model)
        let qEvent = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: "q",
                charactersIgnoringModifiers: "q",
                isARepeat: false,
                keyCode: 12
            ))
        XCTAssertNil(controller.processKeyEvent(qEvent))
        XCTAssertNil(harness.model.reparentCard)
    }

    func testQueuedHighlightsSavesMergeAcrossReparent() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        await support(harness)
        harness.fetcher.reparentDelayNanoseconds = 200_000_000
        harness.fetcher.reparentResponse = Self.previewResponse(
            notePath: Self.notePath, route: "areas/beta")
        harness.model.openChangeParentCard()
        harness.model.selectReparentRow(3)
        await harness.waitForModel { $0.reparentCard?.canApply == true }
        harness.fetcher.reparentResponse = Self.appliedResponse(
            notePath: Self.notePath, route: "areas/beta", vault: harness.vault.path
        )
        harness.model.handleReparentCardKey(.submit)
        await harness.waitForModel { $0.isReparenting }
        XCTAssertEqual(
            harness.library.requestScan(
                queueIfBusy: true, origin: .highlightsSave(pdfs: ["/vault/lib/a.pdf"])),
            .queued
        )
        XCTAssertEqual(
            harness.library.requestScan(
                queueIfBusy: true, origin: .highlightsSave(pdfs: ["/vault/lib/b.pdf"])),
            .queued
        )
        await harness.waitForModel { $0.moveBackOffer != nil }
        await harness.waitForModel(
            { _ in
                harness.fetcher.scanOrigins.contains { origin in
                    if case .highlightsSave(let pdfs) = origin {
                        return pdfs.contains("/vault/lib/a.pdf")
                            && pdfs.contains("/vault/lib/b.pdf")
                    }
                    return false
                }
            },
            label: "merged highlights-save follow-up"
        )
        XCTAssertEqual(
            harness.fetcher.scanOrigins.filter {
                if case .highlightsSave = $0 { return true }
                return false
            }.count,
            1
        )
    }

    func testFollowUpScanWaitsForReparentAdmittedDuringPostScanRefresh() async throws {
        let harness = try makeHarness(targets: Self.cachedTargets())
        await harness.waitForSnapshot(ids: [Self.notePath])
        harness.fetcher.scanDelayNanoseconds = 20_000_000
        harness.fetcher.listDelayNanoseconds = 250_000_000
        harness.fetcher.reparentDelayNanoseconds = 180_000_000
        harness.fetcher.reparentResponse = Self.appliedResponse(
            notePath: Self.notePath, route: "areas/beta", vault: harness.vault.path
        )
        XCTAssertEqual(harness.library.requestScan(queueIfBusy: false), .started)
        await harness.waitForModel { _ in harness.fetcher.scanOrigins.count == 1 }
        XCTAssertEqual(
            harness.library.requestScan(
                queueIfBusy: true, origin: .highlightsSave(pdfs: ["/vault/lib/a.pdf"])),
            .queued
        )
        let lists = harness.fetcher.listCalls
        await harness.waitForModel { _ in harness.fetcher.listCalls > lists }
        let apply = Task {
            try await harness.library.reparentApply(
                notePath: Self.notePath, route: "areas/beta")
        }
        await harness.waitForModel { _ in
            harness.fetcher.reparentCalls.contains { !$0.dryRun }
        }
        XCTAssertEqual(harness.fetcher.scanOrigins.count, 1)
        _ = try await apply.value
        await harness.waitForModel(
            { _ in harness.fetcher.scanOrigins.count == 2 },
            label: "follow-up scan after reparent"
        )
        if case .highlightsSave(let pdfs) = harness.fetcher.scanOrigins.last {
            XCTAssertEqual(pdfs, ["/vault/lib/a.pdf"])
        } else {
            XCTFail("expected the queued highlights-save follow-up")
        }
    }
}

private enum ReparentTestError: Error {
    case boom
}
