import AppKit
import XCTest

@testable import BobMacCapture
@testable import RefsCore

/// The Daily view end to end: the library's plan lane and the panel model
/// against scripted `bob plan` replies, on a clock the test moves.
@MainActor
final class RefsDailyPanelTests: XCTestCase {
    // MARK: - The view

    func testDailyListsTodaysPDFsInBobsOrderAndKeepsQueryAndScope() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        let model = harness.model
        XCTAssertTrue(model.perform(.toggleDaily))

        XCTAssertEqual(model.viewMode, .daily)
        XCTAssertEqual(model.listing.orderedIDs, [Self.beta, Self.gamma, Self.alpha])
        XCTAssertEqual(
            model.listing.sections.map(\.kind), [.daily(.open), .daily(.snoozed), .daily(.closed)])
        XCTAssertEqual(model.selectedID, Self.beta)
        XCTAssertEqual(model.rowContent(for: Self.beta)?.dailyRow?.pomodoro, "READ")

        XCTAssertTrue(model.perform(.move(.nextSection)))
        XCTAssertEqual(model.selectedID, Self.gamma)
        XCTAssertTrue(model.perform(.move(.nextSection)))
        XCTAssertEqual(model.selectedID, Self.alpha)
        XCTAssertTrue(model.perform(.move(.previousSection)))
        XCTAssertEqual(model.selectedID, Self.gamma)

        // Typing searches today's PDFs only.
        model.setQuery("delta")
        XCTAssertEqual(model.listing.orderedIDs, [])
        XCTAssertEqual(model.dailyEmptyState.title, "No daily PDFs match “delta”")
        model.setQuery("alpha")
        XCTAssertEqual(model.listing.orderedIDs, [Self.alpha])

        XCTAssertTrue(model.perform(.toggleDaily))
        XCTAssertEqual(model.viewMode, .library)
        XCTAssertEqual(model.query, "alpha")
        XCTAssertNil(model.rowContent(for: Self.alpha)?.dailyRow)
    }

    func testViewsReplaceEachOtherAndTokensClearOnlyThemselves() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        let model = harness.model
        model.perform(.toggleDaily)
        model.perform(.toggleNewest)
        XCTAssertEqual(model.viewMode, .newest)
        model.perform(.toggleDaily)
        XCTAssertEqual(model.viewMode, .daily)
        model.perform(.toggleTabs)
        XCTAssertEqual(model.viewMode, .tabs)
        XCTAssertEqual(model.listOrder, .ranked)
        model.perform(.toggleDaily)
        XCTAssertEqual(model.viewMode, .daily)
        XCTAssertEqual(model.tabsState, .off)

        model.perform(.setNewest(false))
        model.perform(.setTabsFilter(false))
        XCTAssertEqual(model.viewMode, .daily)
        model.perform(.setDaily(false))
        XCTAssertEqual(model.viewMode, .library)
    }

    func testBackspaceRemovesDailyBeforeTheScope() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        let model = harness.model
        model.perform(.setScope(.papers))
        model.perform(.toggleDaily)
        XCTAssertEqual(model.listing.orderedIDs, [])
        XCTAssertEqual(model.dailyEmptyState.title, "No Papers in today's daily note")

        XCTAssertTrue(model.perform(.deleteBackwardOnEmpty))
        XCTAssertEqual(model.viewMode, .library)
        XCTAssertEqual(model.scope, .papers)
        XCTAssertTrue(model.perform(.deleteBackwardOnEmpty))
        XCTAssertEqual(model.scope, .all)
    }

    func testDailyIsRememberedAndControlCResetsIt() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        let model = harness.model
        model.perform(.toggleDaily)
        model.perform(.select(id: Self.alpha))
        XCTAssertTrue(model.perform(.escape))

        for source: RefsPresentationSource in [.library, .panelSwitch] {
            model.panelDidHide()
            model.prepareForPresentation(source: source)
            XCTAssertEqual(model.viewMode, .daily)
            XCTAssertEqual(model.selectedID, Self.alpha)
        }

        // The Highlights Tabs key borrows the panel, then Daily returns.
        model.panelDidHide()
        model.prepareForPresentation(source: .highlightsTabs)
        XCTAssertEqual(model.viewMode, .tabs)
        model.panelDidHide()
        model.prepareForPresentation(source: .library)
        XCTAssertEqual(model.viewMode, .daily)
        XCTAssertEqual(model.selectedID, Self.alpha)

        XCTAssertTrue(model.perform(.resetView))
        XCTAssertEqual(model.viewMode, .library)
    }

    // MARK: - Loading and support

    func testColdEntryLoadsThenSelectsTheFirstRow() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces), holdingPlan: true)
        let model = harness.model
        model.perform(.toggleDaily)
        XCTAssertEqual(model.viewMode, .daily)
        XCTAssertEqual(model.dailyState, .loading)
        XCTAssertNil(model.selectedID)

        harness.fetcher.releasePlans()
        await harness.wait { $0.listing.orderedIDs.count == 3 }
        XCTAssertEqual(model.dailyState, .ready)
        XCTAssertEqual(model.selectedID, Self.beta)
    }

    func testOlderBobReturnsToThePreviousViewOnlyAfterItsReply() async throws {
        let harness = try await Harness.ready(plan: .withoutDaily, holdingPlan: true)
        let model = harness.model
        model.perform(.toggleNewest)
        model.perform(.select(id: Self.gamma))
        model.perform(.toggleDaily)
        XCTAssertEqual(model.viewMode, .daily)
        XCTAssertNil(model.banner)

        harness.fetcher.releasePlans()
        await harness.wait { $0.viewMode == .newest }
        XCTAssertEqual(model.selectedID, Self.gamma)
        XCTAssertEqual(model.banner?.message, RefsDailyPresentation.olderBobBanner)

        // Known to be too old: the next press never leaves the view.
        await harness.wait { _ in !harness.library.isRefreshingToday }
        model.perform(.toggleDaily)
        XCTAssertEqual(model.viewMode, .newest)
        XCTAssertEqual(model.banner?.message, RefsDailyPresentation.olderBobBanner)

        // An updated Bob works without a relaunch.
        harness.fetcher.setPlan(.daily(Self.threePlaces))
        harness.library.refreshToday(reason: .manual)
        await harness.wait { _ in harness.library.dailySupport == .supported }
        model.perform(.toggleDaily)
        XCTAssertEqual(model.viewMode, .daily)
    }

    func testLateRepliesNeverBringDailyBack() async throws {
        for plan: DailyFetcher.Plan in [.withoutDaily, .daily(Self.threePlaces), .failure] {
            let harness = try await Harness.ready(plan: plan, holdingPlan: true)
            let model = harness.model
            model.perform(.toggleDaily)
            model.perform(.toggleNewest)
            let generation = harness.library.todayRefreshGeneration
            harness.fetcher.releasePlans()
            await harness.wait { _ in
                harness.library.todayRefreshGeneration > generation
                    || harness.library.dailySupport == .failed
            }
            await harness.settle()
            XCTAssertEqual(model.viewMode, .newest)
            XCTAssertNil(model.banner)
        }
    }

    func testCacheFromAnOlderAppLeavesSupportUnknown() async throws {
        let harness = try Harness(plan: .failure)
        harness.fetcher.holdPlans()
        XCTAssertEqual(harness.library.dailySupport, .unknown)
        XCTAssertNil(harness.library.signals.today.daily)
        harness.model.perform(.toggleDaily)
        XCTAssertEqual(harness.model.dailyState, .loading)
        XCTAssertNil(harness.model.banner)
        harness.fetcher.releasePlans()
        await harness.wait { $0.dailyState == .failed }
        XCTAssertEqual(harness.model.viewMode, .daily)
    }

    func testFailedReadKeepsRowsAndRefreshRetriesAnEmptyOne() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        let model = harness.model
        model.perform(.toggleDaily)
        harness.fetcher.setPlan(.failure)
        harness.library.refreshToday(reason: .manual)
        await harness.wait { _ in harness.library.dailySupport == .failed }
        await harness.settle()
        XCTAssertEqual(model.listing.orderedIDs.count, 3)
        XCTAssertEqual(model.dailyState, .ready)

        let cold = try await Harness.ready(plan: .failure)
        cold.model.perform(.toggleDaily)
        await cold.wait { $0.dailyState == .failed }
        XCTAssertEqual(cold.model.dailyEmptyState.title, RefsDailyPresentation.failedMessage)
        cold.fetcher.setPlan(.daily(Self.threePlaces))
        cold.model.perform(.refresh)
        await cold.wait { $0.selectedID == Self.beta }
        XCTAssertEqual(cold.model.dailyState, .ready)
    }

    func testEmptyDayIsNotAFailure() async throws {
        let harness = try await Harness.ready(plan: .daily([]))
        harness.model.perform(.toggleDaily)
        XCTAssertEqual(harness.model.dailyState, .ready)
        XCTAssertEqual(harness.model.dailyEmptyState.title, "No PDFs in today's daily note")
    }

    // MARK: - Midnight

    func testMidnightInBobsZoneClearsRowsAndDropsYesterdaysReply() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        // The Mac travels west; Bob's day still ends in New York.
        harness.library.localTimeZone = { TimeZone(identifier: "America/Los_Angeles")! }
        let model = harness.model
        model.panelIsVisible = { true }
        harness.library.panelVisibilityDidChange(true)
        model.perform(.toggleDaily)
        XCTAssertEqual(model.listing.orderedIDs.count, 3)
        await harness.wait { _ in !harness.library.isRefreshingToday }

        harness.clock.now = Self.instant("2026-12-31T04:59:00Z")
        harness.library.dayDidEnd()
        XCTAssertNotNil(harness.library.signals.today.daily)

        // One minute into New York's 31st, Bob still answers for the 30th.
        harness.clock.now = Self.instant("2026-12-31T05:01:00Z")
        harness.fetcher.holdPlans()
        let calls = harness.fetcher.planCalls
        harness.library.dayDidEnd()
        await harness.wait { $0.listing.orderedIDs.isEmpty }
        XCTAssertEqual(model.dailyState, .loading)
        XCTAssertNil(model.selectedID)
        harness.fetcher.releasePlans()
        await harness.wait { $0.dailyState == .failed }
        XCTAssertEqual(harness.fetcher.planCalls, calls + 2)
        XCTAssertNil(harness.library.signals.today.daily)

        harness.fetcher.setPlan(.daily([Self.row(Self.alpha, .open)], day: "2026-12-31"))
        model.perform(.refresh)
        await harness.wait { $0.listing.orderedIDs == [Self.alpha] }
    }

    func testAHiddenPanelDropsYesterdayOnItsNextShow() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        let model = harness.model
        model.perform(.toggleDaily)
        model.panelDidHide()
        harness.clock.now = Self.instant("2026-12-31T14:00:00Z")
        harness.fetcher.setPlan(.daily([Self.row(Self.gamma, .open)], day: "2026-12-31"))
        harness.library.dayDidEnd()
        XCTAssertNotNil(harness.library.signals.today.daily)

        model.prepareForPresentation()
        XCTAssertEqual(model.listing.orderedIDs, [])
        model.refreshForOpen()
        await harness.wait { $0.listing.orderedIDs == [Self.gamma] }
    }

    // MARK: - Updates while open

    func testAPlanOnlyChangeReordersAndKeepsTheSelection() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        let model = harness.model
        model.perform(.toggleDaily)
        model.perform(.select(id: Self.alpha))
        await harness.publish(
            plan: .daily([Self.row(Self.alpha, .open), Self.row(Self.beta, .closed)]))
        await harness.wait { $0.listing.orderedIDs == [Self.alpha, Self.beta] }
        XCTAssertEqual(model.selectedID, Self.alpha)
        XCTAssertEqual(model.rowContent(for: Self.alpha)?.dailyRow?.place, .open)
    }

    func testALostSelectionStaysEmptyThroughLaterUpdates() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        let model = harness.model
        model.perform(.toggleDaily)
        XCTAssertEqual(model.selectedID, Self.beta)
        await harness.publish(plan: .daily([Self.row(Self.alpha, .open)]))
        await harness.wait { $0.listing.orderedIDs == [Self.alpha] }
        XCTAssertNil(model.selectedID)
        model.perform(.open(.highlights))
        await harness.settle()
        XCTAssertTrue(harness.opener.defaultAppOpens.isEmpty)
        XCTAssertTrue(harness.opener.noteOpens.isEmpty)

        let snapshots = harness.library.snapshotRefreshGeneration
        model.perform(.refresh)
        await harness.wait { _ in harness.library.snapshotRefreshGeneration > snapshots }
        await harness.settle()
        XCTAssertNil(model.selectedID)

        await harness.publish(
            plan: .daily([Self.row(Self.gamma, .open), Self.row(Self.alpha, .open)]))
        await harness.wait { $0.listing.orderedIDs.count == 2 }
        XCTAssertNil(model.selectedID)
        model.perform(.move(.next))
        XCTAssertNotNil(model.selectedID)
    }

    func testAChangeUnderACardWaitsForItToClose() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        let model = harness.model
        model.perform(.toggleDaily)
        model.openRenameCard()
        XCTAssertNotNil(model.renameCard)
        await harness.publish(plan: .daily([Self.row(Self.beta, .open)]))
        await harness.settle()
        XCTAssertEqual(model.listing.orderedIDs.count, 3)

        model.handleRenameCardKey(.cancel)
        XCTAssertNil(model.renameCard)
        await harness.wait { $0.listing.orderedIDs == [Self.beta] }
        XCTAssertEqual(model.selectedID, Self.beta)
    }

    func testArrivalsAndScansNeverMoveDaily() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        let model = harness.model
        model.panelIsVisible = { true }
        model.prepareForPresentation()
        model.perform(.toggleDaily)
        model.perform(.select(id: Self.gamma))
        harness.fetcher.addRecord("epsilon", added: "2026-12-30")
        model.perform(.scan)
        await harness.wait { _ in harness.library.items.count == 5 }
        await harness.settle()
        XCTAssertEqual(model.viewMode, .daily)
        XCTAssertEqual(model.listing.orderedIDs, [Self.beta, Self.gamma, Self.alpha])
        XCTAssertEqual(model.selectedID, Self.gamma)
    }

    func testRenameFollowsBobsNewPath() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        let model = harness.model
        model.perform(.toggleDaily)
        let renamed = "ref/chat/beta_two.md"
        harness.fetcher.rename(from: "beta", to: "beta_two")
        model.openRenameCard()
        model.editRenameDraft("beta_two")
        model.handleRenameCardKey(.submit)
        await harness.wait { $0.selectedID == renamed }
        XCTAssertEqual(model.listing.orderedIDs, [renamed, Self.gamma, Self.alpha])
        XCTAssertEqual(model.viewMode, .daily)
    }

    // MARK: - Command-D

    func testHoldingCommandDTogglesOnceAndTheRepeatsAreConsumed() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        let controller = RefsPanelController(model: harness.model)
        controller.panelIsKey = { true }
        XCTAssertNil(controller.handleKeyDown(Self.commandD()))
        XCTAssertEqual(harness.model.viewMode, .daily)
        for _ in 0..<3 {
            XCTAssertNil(controller.handleKeyDown(Self.commandD(isRepeat: true)))
        }
        XCTAssertEqual(harness.model.viewMode, .daily)
        XCTAssertNil(controller.handleKeyDown(Self.commandD()))
        XCTAssertEqual(harness.model.viewMode, .library)
    }

    func testCommandDBelongsToAnotherWindowWhileRefsIsNotKey() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        let controller = RefsPanelController(model: harness.model)
        controller.panelIsKey = { false }
        let event = Self.commandD()
        XCTAssertTrue(controller.handleKeyDown(event) === event)
        XCTAssertEqual(harness.model.viewMode, .library)
    }

    func testACardKeepsCommandDAwayFromDaily() async throws {
        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        let model = harness.model
        let controller = RefsPanelController(model: model)
        controller.panelIsKey = { true }
        let cards: [(String, () -> Void)] = [
            ("rename", { model.openRenameCard() }),
            ("copy", { model.openCopyCard() }),
            ("today", { model.openTodayLinkCard() }),
            ("scope", { model.openScopeFilterCard() }),
        ]
        for (name, open) in cards {
            model.perform(.resetView)
            open()
            _ = controller.handleKeyDown(Self.commandD())
            XCTAssertEqual(model.viewMode, .library, name)
        }
    }

    /// Capture's Edit → Duplicate Task… has the same key. It must be off while
    /// Refs is up, even though Capture keeps its draft for later.
    func testCapturesDuplicateTaskLeavesCommandDToRefs() async throws {
        let capture = try GotoPanelFixture.duplicate().model
        capture.plainDraft = "Buy milk"
        let delegate = AppDelegate()
        delegate.panelModel = capture
        let commandDItems = AppDelegate.makeMainMenu().items.compactMap(\.submenu)
            .flatMap(\.items)
            .filter {
                $0.keyEquivalent.lowercased() == "d" && $0.keyEquivalentModifierMask == .command
            }
        XCTAssertEqual(commandDItems.map(\.title), ["Duplicate Task…"])
        let duplicate = try XCTUnwrap(commandDItems.first)

        capture.prepareForPresentation()
        XCTAssertTrue(delegate.validateMenuItem(duplicate))

        // Switching to Refs closes Capture and keeps its draft.
        capture.closeRetainingDraft()
        capture.prepareForDismissal()
        XCTAssertFalse(delegate.validateMenuItem(duplicate))

        let harness = try await Harness.ready(plan: .daily(Self.threePlaces))
        let controller = RefsPanelController(model: harness.model)
        controller.panelIsKey = { true }
        XCTAssertNil(controller.handleKeyDown(Self.commandD()))
        XCTAssertEqual(harness.model.viewMode, .daily)
        delegate.duplicateTask(nil)
        XCTAssertFalse(capture.pickerVisible)
        XCTAssertEqual(capture.plainDraft, "Buy milk")
    }

    // MARK: - Support

    private static let alpha = "ref/chat/alpha.md"
    private static let beta = "ref/chat/beta.md"
    private static let gamma = "ref/chat/gamma.md"
    private static let threePlaces = [
        row(beta, .open), row(gamma, .snoozed), row(alpha, .closed),
    ]

    private static func row(_ ref: String, _ place: RefsDailyPlace) -> RefsDailyRef {
        RefsDailyRef(
            ref: ref, place: place,
            pomodoro: place == .snoozed ? nil : "READ",
            timeRange: place == .snoozed ? nil : "1200-1225",
            wakeAt: place == .snoozed ? "1900" : nil,
            task: RefsDailyTask(path: ref, blockID: "ref")
        )
    }

    private static func instant(_ raw: String) -> Date {
        ISO8601DateFormatter().date(from: raw)!
    }

    private static func commandD(isRepeat: Bool = false) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: 0, context: nil, characters: "d", charactersIgnoringModifiers: "d",
            isARepeat: isRepeat, keyCode: 2
        )!
    }

    private final class Clock: @unchecked Sendable {
        var now = RefsDailyPanelTests.noon
    }

    /// Noon on the 30th in New York, where this Bob lives.
    nonisolated private static let noon = Date(timeIntervalSince1970: 1_798_650_000)

    @MainActor
    private final class Harness {
        let clock = Clock()
        let fetcher: DailyFetcher
        let library: RefsLibrary
        let model: RefsPanelModel
        let opener = FakeOpener()

        init(plan: DailyFetcher.Plan) throws {
            fetcher = DailyFetcher(plan: plan)
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
            let vault = root.appendingPathComponent("vault")
            for folder in ["ref", "lib"] {
                try FileManager.default.createDirectory(
                    at: vault.appendingPathComponent(folder), withIntermediateDirectories: true)
            }
            let clock = clock
            library = RefsLibrary(
                fetcher: fetcher,
                snapshotStore: RefsSnapshotStore(
                    fileURL: root.appendingPathComponent("refs-snapshot.json")),
                openLogStore: RefsOpenLogStore(
                    fileURL: root.appendingPathComponent("refs-open-log.json")),
                newMarkStore: RefsNewMarkStore(
                    fileURL: root.appendingPathComponent("refs-new-marks.json")),
                vaultRoot: { vault },
                fileExists: { _ in true },
                spotlight: FakeSpotlight(),
                now: { clock.now }
            )
            model = RefsPanelModel(
                library: library,
                opener: opener,
                highlights: FakeLocator(appURL: nil),
                pasteboard: FakePasteboard(),
                now: { clock.now }
            )
        }

        /// A shown panel with the library loaded, and the plan too unless
        /// `holdingPlan` keeps Bob's answer back until `releasePlans()`.
        static func ready(
            plan: DailyFetcher.Plan, holdingPlan: Bool = false
        ) async throws -> Harness {
            let harness = try Harness(plan: plan)
            if holdingPlan {
                harness.fetcher.holdPlans()
            }
            harness.library.refresh(reason: .manual)
            await harness.wait { _ in
                harness.library.items.count == 4
                    && (holdingPlan || harness.library.dailySupport != .unknown)
            }
            await harness.settle()
            harness.model.prepareForPresentation()
            return harness
        }

        /// Fetches `plan` and waits for the reply to reach the library.
        func publish(plan: DailyFetcher.Plan) async {
            fetcher.setPlan(plan)
            let generation = library.todayRefreshGeneration
            library.refreshToday(reason: .manual)
            await wait { _ in self.library.todayRefreshGeneration > generation }
        }

        /// Lets a publish that already happened reach the model.
        func settle() async {
            try? await Task.sleep(nanoseconds: 150_000_000)
        }

        func wait(
            file: StaticString = #filePath, line: UInt = #line,
            _ condition: @MainActor (RefsPanelModel) -> Bool
        ) async {
            let deadline = Date().addingTimeInterval(10)
            while Date() < deadline {
                if condition(model) {
                    return
                }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            XCTFail("condition not met before timeout", file: file, line: line)
        }
    }
}

/// A four-chat library and a scripted `bob plan`.
private final class DailyFetcher: RefsFetching, @unchecked Sendable {
    enum Plan {
        case daily([RefsDailyRef], day: String = "2026-12-30")
        case withoutDaily
        case failure
    }

    private struct Failure: Error {}

    private let lock = NSLock()
    private var scripted: Plan
    private var isHolding = false
    private var calls = 0
    private var records = ["alpha", "beta", "gamma", "delta"].map { DailyFetcher.record($0) }
    private var renameResponse = RefsRenameResponse()

    init(plan: Plan) {
        scripted = plan
    }

    var planCalls: Int { lock.withLock { calls } }
    func setPlan(_ next: Plan) { lock.withLock { scripted = next } }
    func holdPlans() { lock.withLock { isHolding = true } }
    func releasePlans() { lock.withLock { isHolding = false } }

    func addRecord(_ stem: String, added: String) {
        lock.withLock { records.append(Self.record(stem, added: added)) }
    }

    func rename(from: String, to: String) {
        lock.withLock {
            records = records.map { $0.path == "ref/chat/\(from).md" ? Self.record(to) : $0 }
            renameResponse = RefsRenameResponse(
                schemaVersion: 1,
                ok: true,
                from: RefsRenameLocation(path: "ref/chat/\(from).md", stem: from),
                to: RefsRenameLocation(path: "ref/chat/\(to).md", stem: to),
                outcome: "renamed",
                changed: true
            )
        }
    }

    func list(gitDates: Bool) async throws -> RefsListResponse {
        RefsListResponse(schemaVersion: 1, refs: lock.withLock { records })
    }

    func plan() async throws -> RefsPlanResponse {
        lock.withLock { calls += 1 }
        let deadline = Date().addingTimeInterval(10)
        while lock.withLock({ isHolding }), Date() < deadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        switch lock.withLock({ scripted }) {
        case .daily(let refs, let day):
            return RefsPlanResponse(
                schemaVersion: 3, date: day, dayTimeZone: "America/New_York", dailyRefs: refs)
        case .withoutDaily:
            return RefsPlanResponse(schemaVersion: 3, date: "2026-12-30")
        case .failure:
            throw Failure()
        }
    }

    func show(path: String) async throws -> RefsShowResponse { throw Failure() }
    func scan() async throws -> RefsScanResponse { RefsScanResponse(ok: true) }
    func pull() async throws {}
    func rename(notePath: String, name: String) async throws -> RefsRenameResponse {
        lock.withLock {
            // Bob's next plan names the new path, as the real one does.
            if case .daily(let refs, let day) = scripted, let to = renameResponse.to?.path {
                var daily = RefsDaily(day: day, refs: refs)
                daily.rename(from: notePath, to: to)
                scripted = .daily(daily.refs, day: day)
            }
            return renameResponse
        }
    }

    private static func record(_ stem: String, added: String? = "2026-11-01") -> RefRecord {
        RefRecord(
            path: "ref/chat/\(stem).md",
            link: "[[ref/chat/\(stem)]]",
            title: "Title \(stem)",
            refType: "chat",
            status: "ready",
            readingState: "queued",
            added: added,
            addedSource: added == nil ? nil : "created",
            sourcePDF: "lib/chat/\(stem).pdf"
        )
    }
}
