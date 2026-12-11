import AppKit
import Foundation
import XCTest

@testable import BobMacCapture
@testable import CaptureCore
@testable import RefsCore

/// ⌘P scope filter panel tests: the picker card's A4 outcomes, kind-scope
/// lifecycle parity (Backspace peel, Ctrl-C, the remembered view,
/// Highlights-key sessions, arrival resets), and the refresh-correctness
/// criteria (eligibility reconciliation, the open guard, scoped arrivals,
/// Change Parent moves, vanished scopes, failed refreshes, older bob).
@MainActor
final class RefsScopeFilterPanelTests: XCTestCase {
    private static let blogPath = "ref/papers/blog_paper.md"
    private static let sasePath = "ref/papers/sase_paper.md"
    private static let devPath = "ref/papers/dev_paper.md"
    private static let obsidianPath = "ref/papers/obsidian_paper.md"

    // MARK: - Harness

    @MainActor
    private final class Harness {
        let library: RefsLibrary
        let model: RefsPanelModel
        let fetcher: FakeRefsFetcher
        let opener: FakeOpener
        let vault: URL
        var announcements: [String] = []
        var focusRequests = 0
        var beeps = 0

        init(
            library: RefsLibrary,
            model: RefsPanelModel,
            fetcher: FakeRefsFetcher,
            opener: FakeOpener,
            vault: URL
        ) {
            self.library = library
            self.model = model
            self.fetcher = fetcher
            self.opener = opener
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

        /// Lets the model's coalesced library publication run.
        func settle() async {
            for _ in 0..<5 {
                await Task.yield()
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    private func makeHarness(
        records: [RefRecord] = RefsScopeFilterPanelTests.defaultRecords(),
        loadSnapshot: Bool = true
    ) async throws -> Harness {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let vault = root.appendingPathComponent("scope-filter-test")
        try FileManager.default.createDirectory(
            at: vault.appendingPathComponent("ref/papers"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: vault.appendingPathComponent("lib"),
            withIntermediateDirectories: true
        )
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: records)
        if !loadSnapshot {
            // No cache and every refresh fails, so no snapshot ever lands.
            fetcher.listError = NSError(domain: "test", code: 1)
        }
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
        let opener = FakeOpener()
        let model = RefsPanelModel(
            library: library,
            opener: opener,
            highlights: FakeLocator(appURL: URL(fileURLWithPath: "/Applications/Highlights.app")),
            pasteboard: FakePasteboard(),
            now: { Date() }
        )
        model.reparentPreviewDebounce = {}
        let harness = Harness(
            library: library, model: model, fetcher: fetcher, opener: opener, vault: vault)
        model.scopeFilterAnnouncer = { [weak harness] in harness?.announcements.append($0) }
        model.searchFieldFocuser = { [weak harness] in harness?.focusRequests += 1 }
        model.beep = { [weak harness] in harness?.beeps += 1 }
        if loadSnapshot {
            library.refresh(reason: .manual)
            await harness.waitForSnapshot(ids: Set(records.map(\.path)))
        }
        model.prepareForPresentation()
        return harness
    }

    // MARK: - Fixtures

    private nonisolated static func record(
        _ path: String,
        parent: String?,
        chain: [RefParentChainEntry]?,
        added: String? = nil
    ) -> RefRecord {
        let stem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        return RefRecord(
            path: path,
            link: "[[\(path.replacingOccurrences(of: ".md", with: ""))]]",
            title: "Title \(stem)",
            refType: "papers",
            status: "ready",
            readingState: "queued",
            parent: parent.map { "[[\($0)]]" },
            parentChain: chain,
            added: added,
            addedSource: added == nil ? nil : "created",
            sourcePDF: "lib/papers/\(stem).pdf"
        )
    }

    private nonisolated static let blogChain: [RefParentChainEntry] = [
        .init(route: "sase_blog", kind: "project"),
        .init(route: "sase", kind: "project"),
        .init(route: "dev", kind: "area"),
    ]
    private nonisolated static let saseChain: [RefParentChainEntry] = [
        .init(route: "sase", kind: "project"),
        .init(route: "dev", kind: "area"),
    ]
    private nonisolated static let devChain: [RefParentChainEntry] = [
        .init(route: "dev", kind: "area")
    ]

    private nonisolated static func defaultRecords() -> [RefRecord] {
        [
            record(blogPath, parent: "sase_blog", chain: blogChain),
            record(sasePath, parent: "sase", chain: saseChain),
            record(devPath, parent: "dev", chain: devChain),
            record(obsidianPath, parent: "obsidian_ref", chain: []),
        ]
    }

    private static func todayDateString() -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    /// Applies a scope through the picker exactly as a user would: ⌘P,
    /// type the route, Return.
    private func applyScope(_ route: String, _ harness: Harness) {
        XCTAssertTrue(harness.model.perform(.showScopeFilterCard))
        harness.model.editScopeFilterQuery(route)
        harness.model.handleScopeFilterCardKey(.submit)
    }

    /// Publishes a new bob snapshot and waits until the library holds
    /// exactly these rows with these chains, then lets the model's
    /// coalesced publication run.
    private func setRecords(_ records: [RefRecord], _ harness: Harness) async {
        harness.fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: records)
        harness.library.refresh(reason: .manual)
        let expected = Dictionary(
            uniqueKeysWithValues: records.map { ($0.path, $0.parentChain) })
        await harness.waitForModel(
            { _ in
                let library = harness.library
                guard Set(library.items.map(\.id)) == Set(expected.keys) else { return false }
                return library.items.allSatisfy { expected[$0.id] == $0.parentChain }
            }, label: "library snapshot")
        await harness.settle()
    }

    // MARK: - Picker and A4 outcomes

    func testCommandPAppliesTypedRouteAndReturnsFocusToSearch() async throws {
        let harness = try await makeHarness()
        XCTAssertTrue(harness.model.perform(.showScopeFilterCard))
        let card = try XCTUnwrap(harness.model.scopeFilterCard)
        XCTAssertEqual(card.rows.first?.isAll, true)
        XCTAssertEqual(card.selectedRow?.isAll, true, "All is preselected")
        XCTAssertEqual(harness.announcements.last, RefsScopeFilterPresentation.openAnnouncement)

        harness.model.editScopeFilterQuery("sase")
        XCTAssertEqual(harness.model.scopeFilterCard?.selectedRow?.route, "sase")
        harness.model.handleScopeFilterCardKey(.submit)

        XCTAssertNil(harness.model.scopeFilterCard)
        XCTAssertEqual(harness.model.scopeFilter, .route("sase"))
        XCTAssertEqual(
            Set(harness.model.listing.orderedIDs), [Self.blogPath, Self.sasePath],
            "a scope includes everything filed beneath it")
        XCTAssertEqual(harness.model.listing.totalCount, 2)
        XCTAssertEqual(harness.announcements.last, "Filtered to sase, 2 references")
        XCTAssertEqual(harness.focusRequests, 1)
        XCTAssertTrue(harness.opener.highlightsOpens.isEmpty)
    }

    func testBareReturnOnAllClearsFilterAndNeverOpensAPDF() async throws {
        let harness = try await makeHarness()
        applyScope("dev", harness)
        XCTAssertEqual(harness.model.scopeFilter, .route("dev"))
        XCTAssertEqual(harness.model.listing.totalCount, 3)

        XCTAssertTrue(harness.model.perform(.showScopeFilterCard))
        XCTAssertEqual(harness.model.scopeFilterCard?.selectedRow?.isAll, true)
        harness.model.handleScopeFilterCardKey(.submit)

        XCTAssertNil(harness.model.scopeFilterCard)
        XCTAssertEqual(harness.model.scopeFilter, .all)
        XCTAssertEqual(harness.model.listing.totalCount, 4)
        XCTAssertEqual(harness.announcements.last, "Scope filter cleared")
        XCTAssertTrue(harness.opener.highlightsOpens.isEmpty)
        XCTAssertEqual(harness.focusRequests, 2)
    }

    func testUnfilteredBareReturnClosesAndAlreadyActiveRouteJustCloses() async throws {
        let harness = try await makeHarness()
        let before = harness.model.listing
        XCTAssertTrue(harness.model.perform(.showScopeFilterCard))
        harness.model.handleScopeFilterCardKey(.submit)
        XCTAssertNil(harness.model.scopeFilterCard)
        XCTAssertEqual(harness.model.scopeFilter, .all)
        XCTAssertEqual(harness.model.listing, before)

        applyScope("sase", harness)
        let announced = harness.announcements.count
        XCTAssertTrue(harness.model.perform(.showScopeFilterCard))
        harness.model.editScopeFilterQuery("SASE")
        harness.model.handleScopeFilterCardKey(.submit)
        XCTAssertNil(harness.model.scopeFilterCard)
        XCTAssertEqual(harness.model.scopeFilter, .route("sase"))
        XCTAssertEqual(
            harness.announcements.count, announced + 1,
            "only the open announcement; no re-apply")
    }

    func testZeroMatchReturnDoesNothingAndTabAndRepeatedCommandPAreConsumed() async throws {
        let harness = try await makeHarness()
        XCTAssertTrue(harness.model.perform(.showScopeFilterCard))
        let generation = harness.model.scopeFilterCardGeneration
        XCTAssertTrue(harness.model.perform(.showScopeFilterCard))
        XCTAssertEqual(
            harness.model.scopeFilterCardGeneration, generation, "⌘P never stacks a card")

        let tab = harness.model.scopeFilterCardKeyCommand(
            keyCode: 48, modifiers: [], hasMarkedText: false)
        XCTAssertEqual(tab, .ignore)
        harness.model.handleScopeFilterCardKey(.ignore)
        XCTAssertNotNil(harness.model.scopeFilterCard)

        harness.model.editScopeFilterQuery("zzzz")
        harness.model.handleScopeFilterCardKey(.submit)
        XCTAssertNotNil(harness.model.scopeFilterCard, "zero matches: Return does nothing")
        XCTAssertEqual(harness.model.scopeFilter, .all)
        XCTAssertTrue(harness.opener.highlightsOpens.isEmpty)

        XCTAssertTrue(harness.model.perform(.escape))
        XCTAssertNil(harness.model.scopeFilterCard)
        XCTAssertEqual(harness.model.scopeFilter, .all, "cancel changes nothing")
    }

    func testRowTapCommitsAndMoveWrapsThroughRows() async throws {
        let harness = try await makeHarness()
        XCTAssertTrue(harness.model.perform(.showScopeFilterCard))
        let rows = try XCTUnwrap(harness.model.scopeFilterCard?.visibleRows)
        harness.model.handleScopeFilterCardKey(.move(-1))
        XCTAssertEqual(harness.model.scopeFilterCard?.selectedRow?.id, rows.last?.id)
        harness.model.handleScopeFilterCardKey(.move(1))
        XCTAssertEqual(harness.model.scopeFilterCard?.selectedRow?.isAll, true)

        let index = try XCTUnwrap(rows.firstIndex { $0.route == "obsidian_ref" })
        harness.model.scopeFilterRowTapped(index)
        XCTAssertNil(harness.model.scopeFilterCard)
        XCTAssertEqual(harness.model.scopeFilter, .route("obsidian_ref"))
        XCTAssertEqual(harness.model.listing.orderedIDs, [Self.obsidianPath])
    }

    func testActionsMenuEntryOpensThePicker() async throws {
        let harness = try await makeHarness()
        let sections = harness.model.actionsSections()
        XCTAssertTrue(sections.last?.contains(.filterByScope) == true)
        harness.model.performAction(.filterByScope)
        XCTAssertNotNil(harness.model.scopeFilterCard)
    }

    func testOpeningAnotherCardReplacesThePicker() async throws {
        let harness = try await makeHarness()
        XCTAssertTrue(harness.model.perform(.showScopeFilterCard))
        harness.model.openRenameCard()
        XCTAssertNil(harness.model.scopeFilterCard)
        XCTAssertNotNil(harness.model.renameCard)
        XCTAssertTrue(harness.model.perform(.showScopeFilterCard))
        XCTAssertNotNil(harness.model.scopeFilterCard)
        XCTAssertNil(harness.model.renameCard)
    }

    // MARK: - Selection and lifecycle parity

    func testSelectionStaysWhenStillAdmittedOtherwiseFirstRow() async throws {
        let harness = try await makeHarness()
        XCTAssertTrue(harness.model.perform(.select(id: Self.sasePath)))
        applyScope("dev", harness)
        XCTAssertEqual(harness.model.selectedID, Self.sasePath)

        XCTAssertTrue(harness.model.perform(.select(id: Self.devPath)))
        applyScope("sase_blog", harness)
        XCTAssertEqual(harness.model.selectedID, Self.blogPath)
    }

    func testBackspacePeelsNewestThenScopeFilterThenKind() async throws {
        let harness = try await makeHarness()
        XCTAssertTrue(harness.model.perform(.setScope(.papers)))
        applyScope("sase", harness)
        XCTAssertTrue(harness.model.perform(.toggleNewest))

        XCTAssertTrue(harness.model.perform(.deleteBackwardOnEmpty))
        XCTAssertEqual(harness.model.listOrder, .ranked)
        XCTAssertEqual(harness.model.scopeFilter, .route("sase"))

        XCTAssertTrue(harness.model.perform(.deleteBackwardOnEmpty))
        XCTAssertEqual(harness.model.scopeFilter, .all)
        XCTAssertEqual(harness.model.scope, .papers)
        XCTAssertEqual(harness.announcements.last, "Scope filter cleared")

        XCTAssertTrue(harness.model.perform(.deleteBackwardOnEmpty))
        XCTAssertEqual(harness.model.scope, .all)
        XCTAssertFalse(harness.model.perform(.deleteBackwardOnEmpty))
    }

    func testTokenClearAndControlCReset() async throws {
        let harness = try await makeHarness()
        applyScope("sase", harness)
        XCTAssertTrue(harness.model.perform(.setScopeFilter(.all)))
        XCTAssertEqual(harness.model.scopeFilter, .all)

        applyScope("sase", harness)
        XCTAssertTrue(harness.model.perform(.resetView))
        XCTAssertEqual(harness.model.scopeFilter, .all)
        XCTAssertEqual(harness.model.listing.totalCount, 4)
    }

    func testRememberedViewKeepsScopeAcrossHideShowAndPanelSwitch() async throws {
        let harness = try await makeHarness()
        applyScope("sase", harness)
        XCTAssertTrue(harness.model.perform(.select(id: Self.sasePath)))

        harness.model.panelDidHide()
        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.scopeFilter, .route("sase"))
        XCTAssertEqual(harness.model.selectedID, Self.sasePath)
        XCTAssertEqual(Set(harness.model.listing.orderedIDs), [Self.blogPath, Self.sasePath])

        harness.model.panelDidHide()
        harness.model.prepareForPresentation(source: .panelSwitch)
        XCTAssertEqual(harness.model.scopeFilter, .route("sase"))

        harness.model.prepareForPresentation(source: .scanResults)
        XCTAssertEqual(harness.model.scopeFilter, .all, "fresh-default paths reset the scope")
    }

    func testHighlightsKeySessionClearsThenRestoresTheScope() async throws {
        let harness = try await makeHarness()
        applyScope("sase", harness)
        harness.model.prepareForPresentation(source: .highlightsTabs)
        XCTAssertEqual(harness.model.scopeFilter, .all)
        harness.model.panelDidHide()
        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.scopeFilter, .route("sase"))
        XCTAssertFalse(harness.model.tabsFilter)
        XCTAssertEqual(Set(harness.model.listing.orderedIDs), [Self.blogPath, Self.sasePath])
    }

    func testQualifyingArrivalResetClearsTheScopeOnTheNextShow() async throws {
        let harness = try await makeHarness()
        applyScope("sase", harness)
        harness.model.panelDidHide()
        let arrival = Self.record(
            "ref/papers/new_dev.md", parent: "dev", chain: Self.devChain,
            added: Self.todayDateString())
        await setRecords(Self.defaultRecords() + [arrival], harness)
        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.scopeFilter, .all)
        XCTAssertEqual(harness.model.selectedID, arrival.path)
    }

    // MARK: - Refresh correctness

    func testArrivalsJoinAndAnnounceOnlyWhenTheScopeAdmitsThem() async throws {
        let harness = try await makeHarness()
        applyScope("sase", harness)
        let outside = Self.record("ref/papers/outside.md", parent: "dev", chain: Self.devChain)
        await setRecords(Self.defaultRecords() + [outside], harness)
        XCTAssertFalse(harness.model.listing.contains(id: outside.path))
        XCTAssertEqual(Set(harness.model.listing.orderedIDs), [Self.blogPath, Self.sasePath])

        let inside = Self.record("ref/papers/inside.md", parent: "sase", chain: Self.saseChain)
        await setRecords(Self.defaultRecords() + [outside, inside], harness)
        await harness.waitForModel { $0.listing.contains(id: inside.path) }
        XCTAssertFalse(harness.model.listing.contains(id: outside.path))
    }

    func testOpenPickerBlocksArrivalJoin() async throws {
        let harness = try await makeHarness()
        XCTAssertTrue(harness.model.perform(.showScopeFilterCard))
        let rows = harness.model.scopeFilterCard?.rows
        let arrival = Self.record("ref/papers/inside.md", parent: "sase", chain: Self.saseChain)
        await setRecords(Self.defaultRecords() + [arrival], harness)
        XCTAssertFalse(harness.model.listing.contains(id: arrival.path))
        XCTAssertEqual(harness.model.scopeFilterCard?.rows, rows, "picker rows stay frozen")
    }

    func testRefreshMovingSelectedRowOutOfScopeClearsActionableSelection() async throws {
        let harness = try await makeHarness()
        harness.model.panelIsVisible = { true }
        applyScope("sase", harness)
        XCTAssertTrue(harness.model.perform(.select(id: Self.sasePath)))
        let order = harness.model.listing.orderedIDs

        await setRecords(
            [
                Self.record(Self.blogPath, parent: "sase_blog", chain: Self.blogChain),
                Self.record(Self.sasePath, parent: "dev", chain: Self.devChain),
                Self.record(Self.devPath, parent: "dev", chain: Self.devChain),
                Self.record(Self.obsidianPath, parent: "obsidian_ref", chain: []),
            ], harness)

        await harness.waitForModel { !$0.listing.contains(id: Self.sasePath) }
        XCTAssertEqual(
            harness.model.listing.orderedIDs, order.filter { $0 != Self.sasePath },
            "remaining rows keep their order")
        XCTAssertEqual(harness.model.listing.totalCount, 1)
        XCTAssertNil(harness.model.selectedID)
        XCTAssertEqual(harness.model.scopeFilter, .route("sase"), "never auto-cleared")
        XCTAssertEqual(
            harness.model.banner?.message,
            RefsScopeFilterPresentation.movedOutBanner(title: "Title sase_paper", scope: "sase"))
        XCTAssertFalse(harness.model.perform(.open(.highlights)))
        XCTAssertTrue(harness.opener.highlightsOpens.isEmpty)
    }

    func testCountsFollowTheFrozenRowsWhenARowLeaves() async throws {
        let harness = try await makeHarness()
        applyScope("sase", harness)
        XCTAssertEqual(harness.model.listing.totalCount, 2)
        // dev_paper joins the scope by an edit (not an arrival, so it waits
        // for the next re-rank) while sase_paper leaves it.
        await setRecords(
            [
                Self.record(Self.blogPath, parent: "sase_blog", chain: Self.blogChain),
                Self.record(Self.sasePath, parent: "dev", chain: Self.devChain),
                Self.record(Self.devPath, parent: "sase", chain: Self.saseChain),
                Self.record(Self.obsidianPath, parent: "obsidian_ref", chain: []),
            ], harness)
        await harness.waitForModel { !$0.listing.contains(id: Self.sasePath) }
        XCTAssertEqual(harness.model.listing.orderedIDs, [Self.blogPath])
        XCTAssertEqual(harness.model.listing.totalCount, 1)
        XCTAssertEqual(harness.model.listing.openCount, 1)
    }

    func testRowEditedBackIntoScopeReturnsOnTheNextPublication() async throws {
        let harness = try await makeHarness()
        harness.model.panelIsVisible = { true }
        applyScope("sase", harness)
        XCTAssertTrue(harness.model.perform(.select(id: Self.sasePath)))
        await setRecords(
            [
                Self.record(Self.blogPath, parent: "sase_blog", chain: Self.blogChain),
                Self.record(Self.sasePath, parent: "dev", chain: Self.devChain),
                Self.record(Self.devPath, parent: "dev", chain: Self.devChain),
                Self.record(Self.obsidianPath, parent: "obsidian_ref", chain: []),
            ], harness)
        await harness.waitForModel { !$0.listing.contains(id: Self.sasePath) }

        await setRecords(Self.defaultRecords(), harness)
        await harness.waitForModel { $0.listing.contains(id: Self.sasePath) }
        XCTAssertEqual(Set(harness.model.listing.orderedIDs), [Self.blogPath, Self.sasePath])
        XCTAssertEqual(harness.model.listing.totalCount, 2)
        XCTAssertNotNil(harness.model.selectedID)
    }

    func testOpenChecksEligibilityBeforeTheListingReconciles() async throws {
        let harness = try await makeHarness()
        applyScope("sase", harness)
        XCTAssertTrue(harness.model.perform(.select(id: Self.sasePath)))
        let moved = try XCTUnwrap(harness.library.item(id: Self.sasePath))
        let movedItem = RefItem(
            id: moved.id,
            link: moved.link,
            rawTitle: moved.title.text,
            stem: moved.stem,
            kind: moved.kind,
            state: moved.state,
            isBlocked: false,
            pdfPath: moved.pdfPath,
            parentRoute: "dev",
            parentChain: Self.devChain
        )
        let others = harness.library.items.filter { $0.id != moved.id }
        // Publish synchronously and open before the coalesced model pass.
        harness.library.installSnapshotForPreviews(
            items: others + [movedItem], signals: harness.library.signals, refreshState: .idle)
        XCTAssertEqual(harness.model.selectedID, Self.sasePath)
        XCTAssertTrue(harness.model.perform(.open(.highlights)))
        XCTAssertTrue(harness.opener.highlightsOpens.isEmpty)
        XCTAssertEqual(
            harness.model.banner?.message,
            RefsScopeFilterPresentation.ineligibleOpenBanner(
                title: moved.title.text, scope: "sase"))
    }

    func testScopeThatLostItsLastRefKeepsTokenWithZeroResults() async throws {
        let harness = try await makeHarness()
        applyScope("obsidian_ref", harness)
        await setRecords(Array(Self.defaultRecords().prefix(3)), harness)
        XCTAssertTrue(harness.model.perform(.refresh))
        await harness.waitForModel { $0.listing.orderedIDs.isEmpty }
        XCTAssertEqual(harness.model.scopeFilter, .route("obsidian_ref"))
        XCTAssertEqual(harness.model.listing.totalCount, 0)
    }

    func testFailedRefreshKeepsSnapshotAndScope() async throws {
        let harness = try await makeHarness()
        applyScope("sase", harness)
        harness.fetcher.listError = NSError(domain: "test", code: 1)
        harness.library.refresh(reason: .manual)
        await harness.waitForModel { _ in
            if case .failed = harness.library.refreshState { return true }
            return false
        }
        await harness.settle()
        XCTAssertEqual(harness.model.scopeFilter, .route("sase"))
        XCTAssertEqual(Set(harness.model.listing.orderedIDs), [Self.blogPath, Self.sasePath])
    }

    func testVanishedRouteKeepsPickerOpenWithANote() async throws {
        let harness = try await makeHarness()
        XCTAssertTrue(harness.model.perform(.showScopeFilterCard))
        harness.model.editScopeFilterQuery("obsidian")
        XCTAssertEqual(harness.model.scopeFilterCard?.selectedRow?.route, "obsidian_ref")
        await setRecords(Array(Self.defaultRecords().prefix(3)), harness)
        harness.model.handleScopeFilterCardKey(.submit)
        XCTAssertNotNil(harness.model.scopeFilterCard)
        XCTAssertEqual(
            harness.model.scopeFilterCardNote,
            RefsScopeFilterPresentation.vanishedNote(route: "obsidian_ref"))
        XCTAssertEqual(harness.model.scopeFilter, .all)
        harness.model.editScopeFilterQuery("dev")
        XCTAssertNil(harness.model.scopeFilterCardNote)
    }

    func testOlderBobShowsBannerInsteadOfThePicker() async throws {
        let harness = try await makeHarness(records: [
            Self.record(Self.sasePath, parent: "sase", chain: nil),
            Self.record(Self.devPath, parent: "dev", chain: nil),
        ])
        XCTAssertTrue(harness.model.perform(.showScopeFilterCard))
        XCTAssertNil(harness.model.scopeFilterCard)
        XCTAssertEqual(harness.model.banner?.message, "Scope filter needs a newer bob")
        XCTAssertEqual(harness.model.scopeFilter, .all)
    }

    func testCommandPBeforeTheFirstSnapshotBeeps() async throws {
        let harness = try await makeHarness(loadSnapshot: false)
        XCTAssertFalse(harness.library.hasSnapshot)
        XCTAssertTrue(harness.model.perform(.showScopeFilterCard))
        XCTAssertNil(harness.model.scopeFilterCard)
        XCTAssertEqual(harness.beeps, 1)
    }

    // MARK: - Change Parent

    private nonisolated static func reparentResponse(
        notePath: String, route: String, vault: String, applied: Bool
    ) -> RefsReparentResponse {
        RefsReparentResponse(
            schemaVersion: 1,
            ok: true,
            mode: applied ? "offline" : "dry_run",
            changed: true,
            applied: applied ? true : nil,
            committed: applied ? true : nil,
            references: [
                RefsReparentReference(
                    requested: notePath,
                    path: notePath,
                    title: "Title sase_paper",
                    outcome: "moved",
                    ownership: "live_task",
                    from: RefsReparentParent(route: "sase", kind: "project"),
                    to: RefsReparentParent(route: route, kind: "area"),
                    task: RefsReparentTask(from: "sase", to: route),
                    note: RefsReparentNote(path: notePath),
                    undo: applied
                        ? RefsReparentUndo(
                            label: "move back",
                            argv: [
                                "bob", "ref", "reparent", "-b", vault, "-r", "ref",
                                "--", notePath, "sase",
                            ]
                        ) : nil
                )
            ],
            appliedPaths: applied ? [notePath] : []
        )
    }

    private nonisolated static func movedBackResponse(notePath: String) -> RefsReparentResponse {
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
                    title: "Title sase_paper",
                    outcome: "moved",
                    ownership: "live_task",
                    from: RefsReparentParent(route: "areas/beta", kind: "area"),
                    to: RefsReparentParent(route: "sase", kind: "project"),
                    note: RefsReparentNote(path: notePath)
                )
            ],
            appliedPaths: [notePath]
        )
    }

    func testChangeParentOutOfScopeKeepsTheScopeAndExplains() async throws {
        let harness = try await changeParentOutOfScope()
        XCTAssertEqual(harness.model.scopeFilter, .route("sase"))
        XCTAssertFalse(harness.model.listing.contains(id: Self.sasePath))
        XCTAssertNil(harness.model.selectedID)
        XCTAssertEqual(
            harness.model.banner?.message,
            RefsScopeFilterPresentation.movedOutBanner(
                title: "Title sase_paper", scope: "sase", destination: "areas/beta"))
    }

    func testMoveBackReturnsTheRowAndRetiresTheExitBanner() async throws {
        let harness = try await changeParentOutOfScope()
        harness.fetcher.listResponse = RefsListResponse(
            schemaVersion: 1, refs: Self.defaultRecords())
        harness.fetcher.moveBackResponse = Self.movedBackResponse(notePath: Self.sasePath)
        harness.model.triggerMoveBack()
        await harness.waitForModel { $0.moveBackOffer?.phase == .completed }
        await harness.settle()

        XCTAssertEqual(harness.model.scopeFilter, .route("sase"))
        XCTAssertTrue(harness.model.listing.contains(id: Self.sasePath))
        XCTAssertEqual(harness.model.selectedID, Self.sasePath)
        XCTAssertEqual(harness.model.listing.totalCount, 2)
        XCTAssertNil(harness.model.banner)
    }

    /// Filters to `sase`, selects sase_paper, and moves it to `areas/beta`
    /// through Change Parent, leaving the ⌘Z offer live.
    private func changeParentOutOfScope() async throws -> Harness {
        let harness = try await makeHarness()
        harness.model.panelIsVisible = { true }
        harness.fetcher.reparentCapabilityValue = .supported
        harness.model.updateRefsConfiguration()
        await harness.waitForModel { $0.reparentCapability == .supported }
        harness.model.updateReparentTargets(
            CaptureTargetsSnapshot(
                targets: CaptureTargetsResponse(
                    ok: true,
                    bobDirectory: "/vault",
                    targets: [
                        CaptureTarget(
                            route: "sase", name: "sase", label: "sase", kind: "project",
                            relativePath: "sase.md"),
                        CaptureTarget(
                            route: "areas/beta", name: "beta", label: "beta", kind: "area",
                            relativePath: "areas/beta.md"),
                    ]),
                refreshedAt: Date(),
                stale: false,
                errorDescription: nil
            ))
        applyScope("sase", harness)
        XCTAssertTrue(harness.model.perform(.select(id: Self.sasePath)))

        harness.fetcher.reparentResponse = Self.reparentResponse(
            notePath: Self.sasePath, route: "areas/beta", vault: harness.vault.path,
            applied: false)
        harness.model.openChangeParentCard()
        let index = try XCTUnwrap(
            harness.model.reparentCard?.visibleTargets.firstIndex { $0.route == "areas/beta" })
        harness.model.selectReparentRow(index)
        await harness.waitForModel { $0.reparentCard?.canApply == true }

        harness.fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [
                Self.record(Self.blogPath, parent: "sase_blog", chain: Self.blogChain),
                Self.record(
                    Self.sasePath, parent: "areas/beta",
                    chain: [.init(route: "areas/beta", kind: "area")]),
                Self.record(Self.devPath, parent: "dev", chain: Self.devChain),
                Self.record(Self.obsidianPath, parent: "obsidian_ref", chain: []),
            ])
        harness.fetcher.reparentResponse = Self.reparentResponse(
            notePath: Self.sasePath, route: "areas/beta", vault: harness.vault.path,
            applied: true)
        harness.model.handleReparentCardKey(.submit)
        await harness.waitForModel { $0.moveBackOffer != nil }
        await harness.settle()
        return harness
    }
}
