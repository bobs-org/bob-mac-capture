import AppKit
import Combine
import Foundation
import XCTest

@testable import BobMacCapture
@testable import CaptureCore
@testable import RefsCore

/// Panel model tests against fake-bob plus a fake opener, locator, and
/// Spotlight provider: presentation, query and scope edits, frozen
/// listings under late library updates, open dispatch and banners,
/// navigation and editing, and open history.
@MainActor
final class RefsPanelModelTests: XCTestCase {
    func testPanelVisibilityChangeFiresWhenShownAndHidden() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let controller = RefsPanelController(model: harness.model)
        var changes = 0
        controller.onVisibilityChange = { changes += 1 }

        controller.show()
        XCTAssertEqual(changes, 1)

        controller.hide()
        XCTAssertEqual(changes, 2)
    }

    func testPrepareSelectsFirstRowOfFirstSection() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()

        harness.model.prepareForPresentation()

        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.scope, .all)
        XCTAssertEqual(harness.model.selectedID, harness.model.listing.orderedIDs.first)
        XCTAssertNotNil(harness.model.selectedID)
        XCTAssertNil(harness.model.banner)
    }

    func testPrepareCountsEveryPresentation() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()

        XCTAssertEqual(harness.model.presentationCount, 0)
        harness.model.prepareForPresentation()
        harness.model.selectedRowRect = CGRect(x: 1, y: 2, width: 3, height: 4)
        XCTAssertEqual(harness.model.presentationCount, 1)
        harness.model.prepareForPresentation()
        XCTAssertEqual(harness.model.presentationCount, 2)
        // A fresh presentation clears the previous show's row anchor so
        // the ⌘K menu cannot pop at a stale frame before layout lands.
        XCTAssertNil(harness.model.selectedRowRect)
    }

    func testTodayLinkUsesBobDefaultStaysOpenAndOverlaysTodayPill() async throws {
        let path = "ref/blogs/today_link_test.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test")]
        )
        fetcher.todayLinkResponses = [
            try todayLinkFixture("refs-today-listing.json"),
            try todayLinkFixture("refs-today-linked.json"),
        ]
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }
        var completed: (RefsTodayLinkToast, String)?
        harness.model.todayLinkCompletion = { toast, title in
            XCTAssertEqual(harness.model.pomodoroName(for: path), "CURRENT")
            completed = (toast, title)
        }

        harness.model.openTodayLinkCard()
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        XCTAssertEqual(harness.model.todayLinkCard?.selectedPomodoro?.name, "CURRENT")
        harness.model.handleTodayLinkCardKey(.submit)

        await harness.waitForModel { $0.todayLinkCard == nil }
        XCTAssertEqual(harness.model.selectedID, path)
        XCTAssertEqual(fetcher.todayLinkCalls.map(\.notePath), [path, path])
        XCTAssertEqual(fetcher.todayLinkCalls.map(\.dryRun), [true, false])
        XCTAssertEqual(fetcher.todayLinkCalls.first?.selector, .automatic)
        XCTAssertEqual(completed?.0.title, "Linked under CURRENT")
        XCTAssertEqual(completed?.0.style, .linked)
        XCTAssertEqual(completed?.1, "Rename test reference")
    }

    func testSuccessfulTodayLinkMarksANewRowSeen() async throws {
        let path = "ref/blogs/today_link_test.md"
        let added = todayDateString()
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test", added: added)]
        )
        fetcher.todayLinkResponses = [
            try todayLinkFixture("refs-today-listing.json"),
            try todayLinkFixture("refs-today-linked.json"),
        ]
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }
        let item = try XCTUnwrap(harness.library.item(id: path))
        XCTAssertTrue(RefsRanker.isNew(item, signals: harness.library.signals))

        harness.model.openTodayLinkCard()
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        harness.model.handleTodayLinkCardKey(.submit)
        await harness.waitForModel { $0.todayLinkCard == nil }

        XCTAssertEqual(harness.library.signals.newMarks.mark(for: path)?.state, .seen)
        let updated = try XCTUnwrap(harness.library.item(id: path))
        XCTAssertFalse(RefsRanker.isNew(updated, signals: harness.library.signals))
    }

    func testGuardedTodayLinkLeavesNewUnmarked() async throws {
        let path = "ref/blogs/today_link_test.md"
        let added = todayDateString()
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test", added: added)]
        )
        fetcher.todayLinkResponses = [
            try todayLinkFixture("refs-today-listing.json"),
            try todayLinkFixture("refs-today-link-guard.json"),
        ]
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.openTodayLinkCard()
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        harness.model.handleTodayLinkCardKey(.submit)
        await harness.waitForModel { $0.todayLinkCard == nil }

        XCTAssertNil(harness.library.signals.newMarks.mark(for: path))
        let item = try XCTUnwrap(harness.library.item(id: path))
        XCTAssertTrue(RefsRanker.isNew(item, signals: harness.library.signals))
    }

    func testToggleNewStaysInPlaceUntilTheNextRank() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let now = Date()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        let fresh = RefItem(
            id: "ref/chat/fresh.md",
            link: "[[ref/chat/fresh]]",
            rawTitle: "Fresh arrival",
            stem: "fresh",
            kind: .chat,
            state: .ready,
            isBlocked: false,
            pdfPath: "lib/fresh.pdf",
            added: RefDay(
                year: parts.year ?? 2026, month: parts.month ?? 10, day: parts.day ?? 8
            ),
            addedSource: "created"
        )
        let reading = RefItem(
            id: "ref/chat/reading.md",
            link: "[[ref/chat/reading]]",
            rawTitle: "Reading",
            stem: "reading",
            kind: .chat,
            state: .reading,
            isBlocked: false,
            pdfPath: "lib/reading.pdf"
        )
        harness.model.installForPreviews(
            items: [fresh, reading],
            signals: RefsSignals(now: now, calendar: calendar),
            query: "",
            scope: .all,
            selectedID: fresh.id,
            banner: nil,
            refreshState: .idle
        )
        XCTAssertEqual(harness.model.listing.sectionKind(for: fresh.id), .new)
        XCTAssertEqual(harness.model.newSectionHint, "⌥N Mark Seen")
        XCTAssertEqual(harness.model.rowContent(for: fresh.id)?.isNew, true)
        var beeps = 0
        harness.model.beep = { beeps += 1 }

        XCTAssertTrue(harness.model.perform(.toggleNew))
        XCTAssertEqual(beeps, 0)
        XCTAssertEqual(harness.model.listing.sectionKind(for: fresh.id), .new)
        XCTAssertEqual(harness.model.rowContent(for: fresh.id)?.isNew, false)
        XCTAssertEqual(
            harness.model.rowContent(for: fresh.id)?.whyHere,
            "Seen · leaves New next time you open Bob Refs"
        )
        XCTAssertEqual(harness.model.newSectionHint, "⌥N Mark New")
        XCTAssertEqual(
            try XCTUnwrap(harness.model.actionsSections().dropFirst().first).suffix(1).first,
            .markNew
        )

        harness.model.setQuery("")
        XCTAssertNotEqual(harness.model.listing.sectionKind(for: fresh.id), .new)
        XCTAssertEqual(harness.model.listing.sectionKind(for: fresh.id), .ready)

        XCTAssertTrue(harness.model.perform(.select(id: reading.id)))
        XCTAssertTrue(harness.model.perform(.toggleNew))
        XCTAssertEqual(beeps, 1)
        XCTAssertNil(harness.library.signals.newMarks.mark(for: reading.id))

        harness.model.installForPreviews(
            items: [fresh, reading],
            signals: RefsSignals(now: now, calendar: calendar),
            query: "",
            scope: .all,
            selectedID: nil,
            banner: nil,
            refreshState: .idle
        )
        XCTAssertTrue(harness.model.perform(.toggleNew))
        XCTAssertEqual(beeps, 2)
    }

    func testDelayedListingFailureCannotUnlockFastPathWrite() async throws {
        let path = "ref/blogs/today_link_test.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test")]
        )
        let gate = TodayLinkResponseGate()
        fetcher.todayLinkHandler = { _, _, _ in try await gate.respond() }
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }
        var completions = 0
        harness.model.todayLinkCompletion = { _, _ in completions += 1 }

        harness.model.openTodayLinkCard()
        await gate.waitForRequests(1)
        harness.model.handleTodayLinkCardKey(.submit)
        await gate.waitForRequests(2)
        await gate.resolve(0, with: .failure(RefsTestError.boom))
        await gate.waitForCompletion(0)
        await Task.yield()
        XCTAssertEqual(harness.model.todayLinkCard?.phase, .running)
        XCTAssertTrue(harness.model.perform(.escape))
        harness.model.handleTodayLinkCardKey(.cancel)
        XCTAssertEqual(harness.model.todayLinkCard?.phase, .running)

        await gate.resolve(1, with: .success(try todayLinkFixture("refs-today-linked.json")))
        await harness.waitForModel { $0.todayLinkCard == nil }
        XCTAssertEqual(fetcher.todayLinkCalls.filter { !$0.dryRun }.count, 1)
        XCTAssertEqual(completions, 1)
    }

    func testStaleReloadBlocksOldChoicesUntilFreshRowsArrive() async throws {
        let path = "ref/blogs/today_link_test.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test")]
        )
        let gate = TodayLinkResponseGate()
        fetcher.todayLinkHandler = { _, _, _ in try await gate.respond() }
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.todayLinkPreviewDebounce = {}
        harness.model.openTodayLinkCard()
        await gate.waitForRequests(1)
        await gate.resolve(0, with: .success(try todayLinkFixture("refs-today-listing.json")))
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        harness.model.selectTodayLinkRow(1)
        harness.model.handleTodayLinkCardKey(.submit)
        await gate.resolve(1, with: .success(try todayLinkFixture("refs-today-stale-pomodoro.json")))
        await gate.waitForRequests(3)
        XCTAssertEqual(harness.model.todayLinkCard?.phase, .reloading)
        XCTAssertEqual(harness.model.todayLinkCard?.query, "")
        XCTAssertEqual(harness.model.todayLinkCard?.pomodoros, [])
        harness.model.editTodayLinkQuery("rea")
        harness.model.handleTodayLinkCardKey(.submit)
        XCTAssertEqual(harness.model.todayLinkCard?.phase, .reloading)
        XCTAssertEqual(fetcher.todayLinkCalls.filter { !$0.dryRun }.count, 1)
        await gate.resolve(2, with: .success(try todayLinkFixture("refs-today-listing.json")))
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        XCTAssertEqual(harness.model.todayLinkCard?.query, "rea")
        XCTAssertEqual(harness.model.todayLinkCard?.selectedPomodoro?.name, "READING")
        harness.model.handleTodayLinkCardKey(.submit)
        await harness.waitForModel { $0.todayLinkCard?.phase == .running }
        XCTAssertEqual(fetcher.todayLinkCalls.last?.selector, .entry(ref: "4:ddf7159c"))
        await gate.waitForRequests(4)
        await gate.resolve(3, with: .success(try todayLinkFixture("refs-today-linked.json")))
    }

    func testBobRefusalFixturesStayRefusedWithoutSubmittingWrites() async throws {
        let path = "ref/blogs/today_link_test.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test")]
        )
        fetcher.todayLinkResponses = [
            try todayLinkFixture("refs-today-no-reading-task.json"),
            try todayLinkFixture("refs-today-reading-task-closed.json"),
        ]
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()

        harness.model.openTodayLinkCard()
        await harness.waitForModel {
            $0.todayLinkCard?.phase
                == .refused(
                    message: "reference ref/papers/attention.md has no reading task",
                    hint: "legacy trackerless refs cannot be planned for today"
                )
        }
        XCTAssertTrue(harness.model.perform(.escape))

        harness.model.openTodayLinkCard()
        await harness.waitForModel {
            $0.todayLinkCard?.phase
                == .refused(
                    message: "reading task is already read", hint: nil
                )
        }
        XCTAssertEqual(fetcher.todayLinkCalls.map(\.dryRun), [true, true])
    }

    func testAtoBtoAPreviewErrorsCannotReplaceLatestPreviewOrWrite() async throws {
        let path = "ref/blogs/today_link_test.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test")]
        )
        let gate = TodayLinkResponseGate()
        fetcher.todayLinkHandler = { _, _, _ in try await gate.respond() }
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.todayLinkPreviewDebounce = {}
        harness.model.openTodayLinkCard()
        await gate.waitForRequests(1)
        await gate.resolve(0, with: .success(try todayLinkFixture("refs-today-listing.json")))
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }

        harness.model.editTodayLinkQuery("cur")
        await gate.waitForRequests(2)
        harness.model.editTodayLinkQuery("rea")
        await gate.waitForRequests(3)
        harness.model.editTodayLinkQuery("cur")
        await gate.waitForRequests(4)
        await gate.resolve(2, with: .success(try todayLinkFixture("refs-today-listing.json")))
        await gate.resolve(3, with: .success(try todayLinkFixture("refs-today-listing.json")))
        await harness.waitForModel {
            $0.todayLinkCard?.previewPending == false
                && $0.todayLinkCard?.preview?.capture?.pomodoroName == "CURRENT"
        }
        XCTAssertEqual(harness.model.todayLinkCard?.query, "cur")
        XCTAssertEqual(harness.model.todayLinkCard?.preview?.capture?.pomodoroName, "CURRENT")

        harness.model.editTodayLinkQuery("rea")
        await gate.waitForRequests(5)
        harness.model.handleTodayLinkCardKey(.submit)
        await gate.waitForRequests(6)
        await gate.resolve(1, with: .failure(RefsTestError.boom))
        await gate.resolve(4, with: .success(try todayLinkFixture("refs-today-listing.json")))
        await gate.waitForCompletion(1)
        await gate.waitForCompletion(4)
        await Task.yield()
        XCTAssertEqual(harness.model.todayLinkCard?.phase, .running)
        XCTAssertEqual(fetcher.todayLinkCalls.last?.selector, .entry(ref: "4:ddf7159c"))
        await gate.resolve(5, with: .success(try todayLinkFixture("refs-today-linked.json")))
        await harness.waitForModel { $0.todayLinkCard == nil }
        XCTAssertEqual(fetcher.todayLinkCalls.filter { !$0.dryRun }.count, 1)
    }

    func testClosingAndReopeningDropsOutOfOrderListingResults() async throws {
        let path = "ref/blogs/today_link_test.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test")]
        )
        let gate = TodayLinkResponseGate()
        fetcher.todayLinkHandler = { _, _, _ in try await gate.respond() }
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        var failures: [String] = []
        harness.model.todayLinkFailureNotifier = { message, _ in failures.append(message) }

        harness.model.openTodayLinkCard()
        await gate.waitForRequests(1)
        harness.model.handleTodayLinkCardKey(.cancel)
        XCTAssertNil(harness.model.todayLinkCard)
        harness.model.openTodayLinkCard()
        await gate.waitForRequests(2)
        await gate.resolve(1, with: .success(try todayLinkFixture("refs-today-listing.json")))
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        await gate.resolve(0, with: .failure(RefsTestError.boom))
        await gate.waitForCompletion(0)
        await Task.yield()
        XCTAssertEqual(harness.model.todayLinkCard?.phase, .ready)
        XCTAssertTrue(failures.isEmpty)
    }

    func testReturnSubmitsWithoutWaitingForDebouncedPreview() async throws {
        let path = "ref/blogs/today_link_test.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test")]
        )
        let gate = TodayLinkResponseGate()
        fetcher.todayLinkHandler = { _, _, _ in try await gate.respond() }
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.todayLinkPreviewDebounce = {
            try await Task.sleep(for: .seconds(3_600))
        }
        harness.model.openTodayLinkCard()
        await gate.waitForRequests(1)
        await gate.resolve(0, with: .success(try todayLinkFixture("refs-today-listing.json")))
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        harness.model.editTodayLinkQuery("rea")
        harness.model.handleTodayLinkCardKey(.submit)
        await gate.waitForRequests(2)
        XCTAssertEqual(fetcher.todayLinkCalls.count, 2)
        XCTAssertEqual(fetcher.todayLinkCalls.map(\.dryRun), [true, false])
        XCTAssertEqual(fetcher.todayLinkCalls.last?.selector, .entry(ref: "4:ddf7159c"))
        await gate.resolve(1, with: .success(try todayLinkFixture("refs-today-linked.json")))
        await harness.waitForModel { $0.todayLinkCard == nil }
    }

    func testFailedCardRowTapRecoversAndFailureRefocusesField() async throws {
        let path = "ref/blogs/today_link_test.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test")]
        )
        fetcher.todayLinkResponses = [
            try todayLinkFixture("refs-today-listing.json"),
            RefsTodayLinkResponse(
                ok: false,
                error: RefsTodayLinkFailure(
                    code: "note_changed", message: "The note changed", hint: "Try again"
                )
            ),
            try todayLinkFixture("refs-today-linked.json"),
        ]
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.todayLinkPreviewDebounce = {}
        harness.model.openTodayLinkCard()
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        let beforeFocus = harness.model.todayLinkCardGeneration
        harness.model.handleTodayLinkCardKey(.submit)
        await harness.waitForModel { $0.todayLinkCard?.phase.isFailed == true }
        XCTAssertGreaterThan(harness.model.todayLinkCardGeneration, beforeFocus)
        harness.model.todayLinkRowTapped(0)
        await harness.waitForModel { $0.todayLinkCard == nil }
        XCTAssertEqual(fetcher.todayLinkCalls.filter { !$0.dryRun }.count, 2)
    }

    func testUnselectableReturnAndCommandNBeepAndHiddenWriteNotifiesOnce() async throws {
        let path = "ref/blogs/today_link_test.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test")]
        )
        fetcher.todayLinkResponses = [
            try todayLinkFixture("refs-today-multiple-running.json"),
            try todayLinkFixture("refs-today-linked.json"),
        ]
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        var beeps = 0
        var notifications: [(RefsTodayLinkResponse, String)] = []
        harness.model.todayLinkBeep = { beeps += 1 }
        harness.model.todayLinkNotifier = { response, title in notifications.append((response, title)) }
        harness.model.panelIsVisible = { false }
        harness.model.openTodayLinkCard()
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        harness.model.handleTodayLinkCardKey(.submit)
        if let command = harness.model.todayLinkCardKeyCommand(
            keyCode: 45, modifiers: [.command, .capsLock], hasMarkedText: false
        ) {
            harness.model.handleTodayLinkCardKey(command)
        }
        XCTAssertEqual(beeps, 2)
        harness.model.selectTodayLinkRow(0)
        harness.model.handleTodayLinkCardKey(.submit)
        harness.model.panelDidHide()
        await harness.waitForModel { $0.todayLinkCard == nil }
        XCTAssertEqual(notifications.count, 1)
        XCTAssertEqual(fetcher.todayLinkCalls.filter { !$0.dryRun }.count, 1)
    }

    func testTodayLinkRefreshesTaskSnapshotTodayAndDiscardsInspectorCache() async throws {
        let path = "ref/blogs/today_link_test.md"
        let original = Self.renameRecord(path: path, stem: "today_link_test")
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [original])
        fetcher.todayLinkResponses = [
            try todayLinkFixture("refs-today-listing.json"),
            try todayLinkFixture("refs-today-linked.json"),
        ]
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }
        let oldItem = try XCTUnwrap(harness.library.items.first)
        let cached = RefsShowRow(path: path, ownNotes: "cached before link")
        harness.model.inspectorLoader.installShowRowForPreviews(cached, for: oldItem)
        XCTAssertEqual(harness.model.inspectorLoader.cachedShowRow(for: oldItem), cached)
        let snapshotGeneration = harness.library.snapshotRefreshGeneration
        let todayGeneration = harness.library.todayRefreshGeneration
        harness.model.todayLinkCompletion = { _, _ in
            fetcher.listResponse = RefsListResponse(
                schemaVersion: 1,
                refs: [
                    RefRecord(
                        path: path,
                        link: original.link,
                        title: original.title,
                        refType: original.refType,
                        status: original.status,
                        readingState: original.readingState,
                        task: RefTask(
                            path: "sase.md", blockID: "ref-attention",
                            link: "[[sase#^ref-attention]]", mark: "*"
                        ),
                        sourcePDF: original.sourcePDF
                    )
                ])
            fetcher.planResponse = RefsPlanResponse(
                schemaVersion: 2,
                todayTasks: [
                    RefsPlanTodayTask(
                        path: "sase.md", blockID: "ref-attention",
                        entryName: "CURRENT", statusSymbol: "*"
                    )
                ])
        }
        harness.model.openTodayLinkCard()
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        harness.model.handleTodayLinkCardKey(.submit)
        await harness.waitForModel { _ in
            harness.library.snapshotRefreshGeneration > snapshotGeneration
                && harness.library.todayRefreshGeneration > todayGeneration
                && harness.model.pomodoroName(for: path) == "CURRENT"
        }
        XCTAssertEqual(harness.library.items.first?.task?.mark, "*")
        XCTAssertEqual(
            harness.library.signals.today.entry(for: try XCTUnwrap(harness.library.items.first))?
                .pomodoroName, "CURRENT")
        XCTAssertNotEqual(harness.model.inspectorLoader.cachedShowRow(for: oldItem), cached)
    }

    func testTodayCardsRemainExclusiveAcrossRenameCopyAndEscapeAndRefuseOldBob() async throws {
        let path = "ref/blogs/today_link_test.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test")]
        )
        fetcher.todayLinkResponses = [
            try todayLinkFixture("refs-today-listing.json"),
            RefsTodayLinkResponse(
                ok: false,
                error: RefsTodayLinkFailure(
                    code: "bob_too_old", message: "Update bob", hint: "Install the latest CLI"
                )
            ),
        ]
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()

        harness.model.openTodayLinkCard()
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        harness.model.openCopyCard()
        XCTAssertNil(harness.model.todayLinkCard)
        XCTAssertNotNil(harness.model.copyCard)

        harness.model.openTodayLinkCard()
        await harness.waitForModel {
            $0.todayLinkCard?.phase
                == .refused(
                    message: "Update bob", hint: "Install the latest CLI"
                )
        }
        harness.model.openRenameCard()
        XCTAssertNil(harness.model.todayLinkCard)
        XCTAssertNotNil(harness.model.renameCard)
        harness.model.openTodayLinkCard()
        XCTAssertNil(harness.model.renameCard)
        XCTAssertNotNil(harness.model.todayLinkCard)
        XCTAssertTrue(harness.model.perform(.escape))
        XCTAssertNil(harness.model.todayLinkCard)
    }

    func testHiddenTodayLinkFailureNotifiesOnce() async throws {
        let path = "ref/blogs/today_link_test.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test")]
        )
        fetcher.todayLinkResponses = [
            try todayLinkFixture("refs-today-listing.json"),
            RefsTodayLinkResponse(
                ok: false,
                error: RefsTodayLinkFailure(
                    code: "note_changed", message: "The note changed", hint: "Open it again"
                )
            ),
        ]
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { false }
        var failures: [(String, String?)] = []
        harness.model.todayLinkFailureNotifier = { failures.append(($0, $1)) }
        harness.model.openTodayLinkCard()
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        harness.model.handleTodayLinkCardKey(.submit)
        harness.model.panelDidHide()
        await harness.waitForModel { $0.todayLinkCard?.phase.isFailed == true }
        XCTAssertEqual(failures.count, 1)
        XCTAssertEqual(failures.first?.0, "The note changed")
    }

    func testGuardedWriteDoesNotInventTodayPillAndFailedRefreshKeepsValidOverlay() async throws {
        let path = "ref/blogs/today_link_test.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test")]
        )
        fetcher.todayLinkResponses = [
            try todayLinkFixture("refs-today-listing.json"),
            try todayLinkFixture("refs-today-link-guard.json"),
            try todayLinkFixture("refs-today-listing.json"),
            try todayLinkFixture("refs-today-linked.json"),
        ]
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.openTodayLinkCard()
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        harness.model.handleTodayLinkCardKey(.submit)
        await harness.waitForModel { $0.todayLinkCard == nil }
        XCTAssertNil(harness.model.pomodoroName(for: path))

        fetcher.listError = RefsTestError.boom
        fetcher.planError = RefsTestError.boom
        harness.model.openTodayLinkCard()
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        let todayGeneration = harness.library.todayRefreshGeneration
        harness.model.handleTodayLinkCardKey(.submit)
        await harness.waitForModel { $0.todayLinkCard == nil }
        let item = try XCTUnwrap(harness.library.items.first)
        await harness.waitForModel { _ in
            if case .failed = harness.library.refreshState { return true }
            return false
        }
        XCTAssertEqual(harness.library.todayRefreshGeneration, todayGeneration)
        XCTAssertNil(harness.library.signals.today.entry(for: item))
        XCTAssertEqual(harness.model.pomodoroName(for: path), "CURRENT")
    }

    func testRepeatedTodayLinksEachKeepTheirOutcomeAndPill() async throws {
        let path = "ref/blogs/today_link_test.md"
        let fetcher = FakeRefsFetcher()
        let base = Self.renameRecord(path: path, stem: "today_link_test")
        let item = RefRecord(
            path: path,
            link: base.link,
            title: base.title,
            refType: base.refType,
            status: base.status,
            readingState: base.readingState,
            task: RefTask(
                path: "sase.md", blockID: "ref-attention",
                link: "[[sase#^ref-attention]]", mark: "*"
            ),
            sourcePDF: base.sourcePDF
        )
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [item])
        fetcher.planResponse = RefsPlanResponse(
            schemaVersion: 2,
            todayTasks: [
                RefsPlanTodayTask(
                    path: "sase.md", blockID: "ref-attention", entryName: "CURRENT", statusSymbol: "*"
                )
            ])
        fetcher.todayLinkResponses = [
            try todayLinkFixture("refs-today-listing.json"),
            try todayLinkFixture("refs-today-linked.json"),
            try todayLinkFixture("refs-today-listing.json"),
            try todayLinkFixture("refs-today-already-current.json"),
        ]
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }
        var outcomes: [RefsTodayLinkToast.Style] = []
        harness.model.todayLinkCompletion = { toast, _ in outcomes.append(toast.style) }

        harness.model.openTodayLinkCard()
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        harness.model.handleTodayLinkCardKey(.submit)
        await harness.waitForModel { $0.todayLinkCard == nil }

        harness.model.openTodayLinkCard()
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        harness.model.handleTodayLinkCardKey(.submit)
        await harness.waitForModel { $0.todayLinkCard == nil }
        await harness.waitForModel { $0.pomodoroName(for: path) == "READING" }
        XCTAssertEqual(outcomes, [.linked, .already])
        XCTAssertEqual(fetcher.todayLinkCalls.filter { !$0.dryRun }.count, 2)
    }

    func testRenameUsesBobDestinationMigratesHistoryAndNotifiesWhenHidden() async throws {
        let oldPath = "ref/blogs/old_stem.md"
        let newPath = "ref/blogs/new_stem.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: oldPath, stem: "old_stem")]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [oldPath])
        harness.model.prepareForPresentation()
        let openedAt = Date().addingTimeInterval(-3_600)
        harness.openLogStore.append(RefsOpenEvent(path: oldPath, at: openedAt))
        fetcher.renameResponse = RefsRenameResponse(
            schemaVersion: 1,
            ok: true,
            from: RefsRenameLocation(path: oldPath, stem: "old_stem"),
            to: RefsRenameLocation(path: newPath, stem: "new_stem"),
            links: RefsRenameLinks(rewritten: 1, files: ["sase.md"]),
            outcome: "renamed",
            changed: true
        )
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: newPath, stem: "new_stem")]
        )
        harness.model.panelIsVisible = { false }
        var notifications: [RefsRenameResponse] = []
        harness.model.renameNotifier = { notifications.append($0) }

        harness.model.openRenameCard()
        XCTAssertEqual(harness.model.renameCard?.draftStem, "old_stem")
        harness.model.editRenameDraft("new_stem")
        harness.model.handleRenameCardKey(.submit)
        harness.model.panelDidHide()

        await harness.waitForModel { $0.renameCard == nil && $0.selectedID == newPath }
        XCTAssertEqual(fetcher.renameCalls.map(\.notePath), [oldPath])
        XCTAssertEqual(fetcher.renameCalls.map(\.name), ["new_stem"])
        XCTAssertEqual(harness.library.items.map(\.id), [newPath])
        XCTAssertEqual(harness.model.renameStatus, "Renamed → new_stem.pdf · 1 link updated")
        XCTAssertEqual(harness.library.signals.opens.count(newPath), 1)
        XCTAssertEqual(harness.library.signals.opens.count(oldPath), 0)
        XCTAssertEqual(notifications, [fetcher.renameResponse])
    }

    func testRenameKeepsRunningWhenHiddenAndShowsBobErrorsInline() async throws {
        let oldPath = "ref/blogs/old_stem.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: oldPath, stem: "old_stem")]
        )
        fetcher.renameDelayNanoseconds = 100_000_000
        fetcher.renameResponse = RefsRenameResponse(
            schemaVersion: 1,
            ok: false,
            error: RefsRenameFailure(
                code: "name_taken",
                message: "That filename is already in use.",
                hint: "Choose a different filename."
            )
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [oldPath])
        harness.model.prepareForPresentation()
        var failures: [(message: String, hint: String?)] = []
        harness.model.renameFailureNotifier = { failures.append(($0, $1)) }
        harness.model.openRenameCard()
        let openedGeneration = harness.model.renameCardGeneration
        harness.model.editRenameDraft("taken")
        harness.model.handleRenameCardKey(.submit)
        harness.model.panelDidHide()

        XCTAssertTrue(harness.model.isRenaming)
        await harness.waitForModel {
            if case .failed(let message, let hint) = $0.renameCard?.phase {
                return message == "That filename is already in use."
                    && hint == "Choose a different filename."
            }
            return false
        }
        XCTAssertEqual(harness.model.renameCard?.draftStem, "taken")
        XCTAssertEqual(harness.model.selectedID, oldPath)
        // The failure lands while hidden, so it notifies, and the
        // running-to-failed transition refocuses the field.
        XCTAssertEqual(failures.count, 1)
        let failure = try XCTUnwrap(failures.first)
        XCTAssertEqual(failure.message, "That filename is already in use.")
        XCTAssertEqual(failure.hint, "Choose a different filename.")
        XCTAssertEqual(harness.model.renameCardGeneration, openedGeneration + 1)

        harness.model.prepareForPresentation()
        // The failed card is re-presented with its inline error and
        // draft instead of closed, and refocused.
        if case .failed(let message, let hint) = harness.model.renameCard?.phase {
            XCTAssertEqual(message, "That filename is already in use.")
            XCTAssertEqual(hint, "Choose a different filename.")
        } else {
            XCTFail("failed rename card was closed by prepareForPresentation")
        }
        XCTAssertEqual(harness.model.renameCard?.draftStem, "taken")
        XCTAssertEqual(harness.model.renameCardGeneration, openedGeneration + 2)
    }

    func testRetryableCoordinationRenameErrorsRetainDraftAndDoNotAnnounceSuccess() async throws {
        let oldPath = "ref/blogs/old_stem.md"
        let retryableFailures = [
            (
                code: "coordination_timeout",
                message: "Highlights didn't answer; no rename was written.",
                hint: "Close it in Highlights and retry the rename."
            ),
            (
                code: "marker_changed",
                message: "The marker changed in Highlights; no files were written.",
                hint: "Close it in Highlights and retry the rename."
            ),
        ]

        for expected in retryableFailures {
            let fetcher = FakeRefsFetcher()
            fetcher.listResponse = RefsListResponse(
                schemaVersion: 1,
                refs: [Self.renameRecord(path: oldPath, stem: "old_stem")]
            )
            fetcher.renameResponse = RefsRenameResponse(
                schemaVersion: 1,
                ok: false,
                error: RefsRenameFailure(
                    code: expected.code,
                    message: expected.message,
                    hint: expected.hint
                )
            )
            let harness = try makeRenameHarness(fetcher: fetcher)
            await harness.waitForSnapshot(ids: [oldPath])
            harness.model.prepareForPresentation()

            var failures: [(message: String, hint: String?)] = []
            var successNotifications: [RefsRenameResponse] = []
            var announcements: [String] = []
            harness.model.renameFailureNotifier = { failures.append(($0, $1)) }
            harness.model.renameNotifier = { successNotifications.append($0) }
            harness.model.renameAnnouncer = { announcements.append($0) }
            harness.model.openRenameCard()
            harness.model.editRenameDraft("retry_after_hold")
            harness.model.handleRenameCardKey(.submit)
            harness.model.panelDidHide()

            await harness.waitForModel {
                if case .failed(let message, let hint) = $0.renameCard?.phase {
                    return message == expected.message && hint == expected.hint
                }
                return false
            }

            XCTAssertEqual(harness.model.renameCard?.draftStem, "retry_after_hold")
            XCTAssertEqual(harness.model.selectedID, oldPath)
            XCTAssertNil(harness.model.renameStatus)
            XCTAssertTrue(successNotifications.isEmpty)
            XCTAssertTrue(announcements.isEmpty)
            XCTAssertEqual(failures.count, 1)
            XCTAssertEqual(failures.first?.message, expected.message)
            XCTAssertEqual(failures.first?.hint, expected.hint)

            harness.model.prepareForPresentation()
            if case .failed(let message, let hint) = harness.model.renameCard?.phase {
                XCTAssertEqual(message, expected.message)
                XCTAssertEqual(hint, expected.hint)
            } else {
                XCTFail("retryable rename error was not shown on the restored card")
            }
            XCTAssertEqual(harness.model.renameCard?.draftStem, "retry_after_hold")
            XCTAssertEqual(harness.model.selectedID, oldPath)
            XCTAssertNil(harness.model.renameStatus)
            XCTAssertTrue(successNotifications.isEmpty)
            XCTAssertTrue(announcements.isEmpty)
        }
    }

    func testRenameMapsOlderBobFailureToInlineUpdateMessage() async throws {
        let oldPath = "ref/blogs/old_stem.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: oldPath, stem: "old_stem")]
        )
        fetcher.renameError = BobClientError.processFailed(
            command: ["bob", "ref", "rename"],
            exitStatus: 2,
            stderr: "unknown command"
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [oldPath])
        harness.model.prepareForPresentation()
        harness.model.openRenameCard()
        harness.model.handleRenameCardKey(.submit)

        await harness.waitForModel {
            if case .failed(let message, _) = $0.renameCard?.phase {
                return message == "This bob can't rename references yet — update bob on this Mac"
            }
            return false
        }
    }

    func testRenameDuringScanFailsWithHumanBusyMessage() async throws {
        let oldPath = "ref/blogs/old_stem.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: oldPath, stem: "old_stem")]
        )
        fetcher.scanDelayNanoseconds = 500_000_000
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [oldPath])
        harness.model.prepareForPresentation()
        XCTAssertTrue(harness.model.perform(.scan))
        await harness.waitForScanStart()
        harness.model.openRenameCard()
        harness.model.handleRenameCardKey(.submit)

        await harness.waitForModel {
            if case .failed(let message, let hint) = $0.renameCard?.phase {
                return message == "The library is busy — try again when it finishes."
                    && hint == nil
            }
            return false
        }
    }

    func testRenameUnchangedShowsAlreadyNamedStatus() async throws {
        let oldPath = "ref/blogs/old_stem.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: oldPath, stem: "old_stem")]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [oldPath])
        harness.model.prepareForPresentation()
        fetcher.renameResponse = RefsRenameResponse(
            schemaVersion: 1,
            ok: true,
            from: RefsRenameLocation(path: oldPath, stem: "old_stem"),
            to: RefsRenameLocation(path: oldPath, stem: "old_stem"),
            links: RefsRenameLinks(rewritten: 0, files: []),
            outcome: "unchanged",
            changed: false
        )

        harness.model.openRenameCard()
        harness.model.handleRenameCardKey(.submit)

        await harness.waitForModel { $0.renameCard == nil && $0.renameStatus != nil }
        XCTAssertEqual(harness.model.renameStatus, "Already named old_stem.pdf")
        XCTAssertEqual(harness.model.selectedID, oldPath)
    }

    func testRenameStatusClearsOnNextPresentation() async throws {
        let oldPath = "ref/blogs/old_stem.md"
        let newPath = "ref/blogs/new_stem.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: oldPath, stem: "old_stem")]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [oldPath])
        await succeedRename(
            harness: harness,
            fetcher: fetcher,
            oldPath: oldPath,
            newPath: newPath,
            oldStem: "old_stem",
            newStem: "new_stem"
        )

        harness.model.prepareForPresentation()
        XCTAssertNil(harness.model.renameStatus)
    }

    func testRenameStatusClearsWhenRefreshStarts() async throws {
        let oldPath = "ref/blogs/old_stem.md"
        let newPath = "ref/blogs/new_stem.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: oldPath, stem: "old_stem")]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [oldPath])
        await succeedRename(
            harness: harness,
            fetcher: fetcher,
            oldPath: oldPath,
            newPath: newPath,
            oldStem: "old_stem",
            newStem: "new_stem"
        )

        harness.library.refresh(reason: .manual)
        await harness.waitForModel { $0.renameStatus == nil }
    }

    func testRenameStatusClearsWhenScanStarts() async throws {
        let oldPath = "ref/blogs/old_stem.md"
        let newPath = "ref/blogs/new_stem.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: oldPath, stem: "old_stem")]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [oldPath])
        await succeedRename(
            harness: harness,
            fetcher: fetcher,
            oldPath: oldPath,
            newPath: newPath,
            oldStem: "old_stem",
            newStem: "new_stem"
        )

        fetcher.scanDelayNanoseconds = 500_000_000
        XCTAssertTrue(harness.model.perform(.scan))
        await harness.waitForModel { $0.renameStatus == nil && $0.isScanning }
    }

    private func succeedRename(
        harness: Harness,
        fetcher: FakeRefsFetcher,
        oldPath: String,
        newPath: String,
        oldStem: String,
        newStem: String
    ) async {
        fetcher.renameResponse = RefsRenameResponse(
            schemaVersion: 1,
            ok: true,
            from: RefsRenameLocation(path: oldPath, stem: oldStem),
            to: RefsRenameLocation(path: newPath, stem: newStem),
            links: RefsRenameLinks(rewritten: 1, files: ["sase.md"]),
            outcome: "renamed",
            changed: true
        )
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: newPath, stem: newStem)]
        )
        harness.model.prepareForPresentation()
        harness.model.openRenameCard()
        harness.model.editRenameDraft(newStem)
        harness.model.handleRenameCardKey(.submit)
        await harness.waitForModel { $0.renameStatus != nil }
    }

    func testRenameTextEditingKeysPassThroughControllerAndEscapeClosesCardFirst() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        let item = try XCTUnwrap(harness.model.selectedItem)
        harness.model.installForPreviews(
            items: [item], signals: harness.model.signals, query: "", scope: .all,
            selectedID: item.id,
            banner: RefsBanner(kind: .error, message: "boom", actions: []),
            refreshState: .idle
        )
        harness.model.openRenameCard()
        let controller = RefsPanelController(model: harness.model)
        let textEvent = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: "x",
                charactersIgnoringModifiers: "x",
                isARepeat: false,
                keyCode: 7
            ))
        XCTAssertTrue(controller.processKeyEvent(textEvent) === textEvent)

        XCTAssertTrue(harness.model.perform(.escape))
        XCTAssertNil(harness.model.renameCard)
        XCTAssertEqual(harness.model.banner?.message, "boom")
        XCTAssertEqual(harness.model.selectedID, item.id)
    }

    func testRenameFieldPrefillsStemAndTakesFirstResponderWithTextSelected() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        let controller = RefsPanelController(model: harness.model)
        controller.prewarm()
        controller.show()
        let item = try XCTUnwrap(harness.model.selectedItem)
        harness.model.openRenameCard()

        let deadline = Date().addingTimeInterval(1)
        var field: NSTextField?
        while Date() < deadline {
            controller.makePanelIfNeeded().contentView?.layoutSubtreeIfNeeded()
            field = RefsPanelController.findRenameField(
                in: controller.makePanelIfNeeded().contentView
            )
            if field?.currentEditor() != nil {
                break
            }
            try? await Task.sleep(for: .milliseconds(20))
        }

        let renameField = try XCTUnwrap(field)
        let editor = try XCTUnwrap(renameField.currentEditor() as? NSTextView)
        XCTAssertEqual(renameField.stringValue, item.stem)
        XCTAssertEqual(
            editor.selectedRange(),
            NSRange(location: 0, length: item.stem.utf16.count)
        )
        controller.hide()
    }

    func testTodayLinkFailureRefocusesItsFilterField() async throws {
        let path = "ref/blogs/today_link_test.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test")]
        )
        fetcher.todayLinkResponses = [
            try todayLinkFixture("refs-today-listing.json"),
            RefsTodayLinkResponse(
                ok: false,
                error: RefsTodayLinkFailure(
                    code: "note_changed", message: "The note changed", hint: "Try again"
                )
            ),
        ]
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        let controller = RefsPanelController(model: harness.model)
        controller.prewarm()
        controller.show()
        try await Task.sleep(for: .milliseconds(100))
        harness.model.panelIsVisible = { true }
        harness.model.openTodayLinkCard()
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        harness.model.handleTodayLinkCardKey(.submit)
        await harness.waitForModel { $0.todayLinkCard?.phase.isFailed == true }

        let panel = controller.makePanelIfNeeded()
        let deadline = Date().addingTimeInterval(1)
        var field: NSTextField?
        while Date() < deadline {
            panel.contentView?.layoutSubtreeIfNeeded()
            field = RefsPanelController.findTodayLinkField(in: panel.contentView)
            if field?.currentEditor() != nil { break }
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertNotNil(field?.currentEditor())
        controller.hide()
    }

    func testShowCopyCardConsumesTheCommandWithoutASelection() async throws {
        let harness = try makeHarness()
        harness.model.installForPreviews(
            items: [],
            signals: RefsSignals(),
            query: "",
            scope: .all,
            selectedID: nil,
            banner: nil,
            refreshState: .idle
        )

        XCTAssertTrue(harness.model.perform(.showCopyCard))
        XCTAssertNil(harness.model.copyCard)
    }

    func testCopyCardKeepsItsFrozenItemAndCompletesAfterOneWrite() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let original = Self.twoPreviewItems()[0]
        harness.model.installForPreviews(
            items: [original],
            signals: harness.model.signals,
            query: "",
            scope: .all,
            selectedID: original.id,
            banner: nil,
            refreshState: .idle
        )
        var completions: [RefsCopyRow] = []
        harness.model.copyCompletion = { completions.append($0) }

        XCTAssertTrue(harness.model.perform(.showCopyCard))
        XCTAssertEqual(harness.model.copyCard?.item.rawTitle, "Alpha")
        let changed = RefItem(
            id: original.id,
            link: original.link,
            rawTitle: "Changed after opening",
            stem: original.stem,
            kind: original.kind,
            state: original.state,
            isBlocked: original.isBlocked,
            pdfPath: original.pdfPath
        )
        harness.model.installForPreviews(
            items: [changed],
            signals: harness.model.signals,
            query: "",
            scope: .all,
            selectedID: original.id,
            banner: nil,
            refreshState: .idle
        )

        harness.model.handleCopyCardKey(
            characters: "t",
            keyCode: 17,
            modifiers: []
        )

        XCTAssertEqual(harness.pasteboard.strings, ["Alpha"])
        XCTAssertEqual(completions.map(\.confirmationTitle), ["Copied Title"])
        XCTAssertNil(harness.model.copyCard)
    }

    func testCopyCardVideoMomentTypesPastesAndCancels() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let video = RefItem(
            id: "ref/videos/goku.md",
            link: "[[ref/videos/goku]]",
            rawTitle: "Goku video",
            stem: "goku",
            kind: .video,
            state: .ready,
            isBlocked: false,
            pdfPath: "lib/videos/goku.pdf",
            urls: ["https://www.youtube.com/watch?v=CikQoscoTsQ"]
        )
        harness.model.installForPreviews(
            items: [video],
            signals: harness.model.signals,
            query: "",
            scope: .all,
            selectedID: video.id,
            banner: nil,
            refreshState: .idle
        )
        var completions: [RefsCopyRow] = []
        harness.model.copyCompletion = { completions.append($0) }

        XCTAssertTrue(harness.model.perform(.showCopyCard))
        harness.model.handleCopyCardKey(characters: "v", keyCode: 9, modifiers: [])
        XCTAssertEqual(harness.model.copyCard?.isVideoMomentEntry, true)
        harness.model.handleCopyCardKey(characters: "1", keyCode: 18, modifiers: [])
        harness.model.handleCopyCardKey(characters: ":", keyCode: 41, modifiers: .shift)
        harness.model.handleCopyCardKey(characters: "2", keyCode: 19, modifiers: [])
        harness.model.handleCopyCardKey(characters: "3", keyCode: 20, modifiers: [])
        harness.model.handleCopyCardKey(characters: "\r", keyCode: 36, modifiers: [])

        let expected = "[1:23](https://www.youtube.com/watch?v=CikQoscoTsQ&t=83s)"
        XCTAssertEqual(harness.pasteboard.strings, [expected])
        XCTAssertEqual(completions.map(\.confirmationTitle), ["Copied Video Moment"])
        XCTAssertNil(harness.model.copyCard)

        // ⌘V pastes a timestamped YouTube link (even when the ID carries Q).
        harness.pasteboard.pasteString = "https://youtu.be/CikQoscoTsQ?t=1m23s\n"
        XCTAssertTrue(harness.model.perform(.showCopyCard))
        harness.model.handleCopyCardKey(characters: "v", keyCode: 9, modifiers: [])
        harness.model.handleCopyCardKey(characters: "v", keyCode: 9, modifiers: .command)
        harness.model.handleCopyCardKey(characters: "\r", keyCode: 36, modifiers: [])
        XCTAssertEqual(harness.pasteboard.strings, [expected, expected])
        XCTAssertNil(harness.model.copyCard)

        // Esc, Ctrl-[, and bare Q each back out of the moment entry without closing the card.
        XCTAssertTrue(harness.model.perform(.showCopyCard))
        for (chars, code, mods) in [
            (nil as String?, UInt16(53), RefsCopyKeyModifiers([])),
            ("[", UInt16(33), RefsCopyKeyModifiers.control),
            ("q", UInt16(12), RefsCopyKeyModifiers([])),
        ] {
            harness.model.handleCopyCardKey(characters: "v", keyCode: 9, modifiers: [])
            XCTAssertEqual(harness.model.copyCard?.isVideoMomentEntry, true)
            harness.model.handleCopyCardKey(characters: chars, keyCode: code, modifiers: mods)
            XCTAssertEqual(harness.model.copyCard?.isVideoMomentEntry, false)
            XCTAssertNotNil(harness.model.copyCard)
        }
    }

    func testQueuedDigitCopiesWhenTheShowLoaderReturns() async throws {
        let showFixture = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("json")
        let showJSON =
            #"{"ok":true,"schema_version":1,"command":"ref show","generated_at":"2026-10-14T00:00:00","refs":[{"path":"ref/chat/small_reading.md","annotations":[{"kind":"highlight","quote":"Loaded quote","comment":"Loaded comment"}]}]}"#
        try Data(showJSON.utf8).write(to: showFixture)
        defer { try? FileManager.default.removeItem(at: showFixture) }

        let harness = try makeHarness(environment: [
            "FAKE_BOB_REFS_SHOW_FIXTURE": showFixture.path
        ])
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.copyCardNoteCapacity = 9
        let id = "ref/chat/small_reading.md"
        XCTAssertTrue(harness.model.perform(.select(id: id)))
        var completions: [RefsCopyRow] = []
        harness.model.copyCompletion = { completions.append($0) }

        harness.model.openCopyCard()
        XCTAssertEqual(harness.model.copyCard?.notes, .loading)
        harness.model.handleCopyCardKey(characters: "1", keyCode: 18, modifiers: [])
        XCTAssertEqual(harness.model.copyCard?.pending, .note(1))
        XCTAssertEqual(
            harness.model.copyCard?.message?.text,
            "Waiting for notes… esc cancels"
        )

        await harness.waitForModel { $0.copyCard == nil && harness.pasteboard.strings.count == 1 }
        XCTAssertTrue(
            harness.pasteboard.strings.first?.contains("Comment: Loaded comment") == true
        )
        XCTAssertEqual(completions.map(\.confirmationTitle), ["Copied Note 1"])
        XCTAssertEqual(harness.pasteboard.strings.count, 1)
    }

    func testCommandKFromCopyCardClosesItAndPresentsActions() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let item = Self.twoPreviewItems()[0]
        harness.model.installForPreviews(
            items: [item], signals: harness.model.signals, query: "", scope: .all,
            selectedID: item.id, banner: nil, refreshState: .idle
        )
        var actionsPresented = 0
        harness.model.actionsPresenter = { actionsPresented += 1 }
        harness.model.openCopyCard()

        harness.model.handleCopyCardKey(characters: "k", keyCode: 40, modifiers: .command)

        XCTAssertNil(harness.model.copyCard)
        XCTAssertEqual(actionsPresented, 1)
    }

    func testModelEscapeClosesCopyCardBeforeBannerQueryAndScope() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let item = Self.twoPreviewItems()[0]
        let banner = RefsBanner(kind: .error, message: "boom", actions: [.tryAgain])
        harness.model.installForPreviews(
            items: [item], signals: harness.model.signals, query: "alpha",
            scope: .chats, selectedID: item.id, banner: banner, refreshState: .idle
        )
        harness.model.openCopyCard()

        XCTAssertTrue(harness.model.perform(.escape))

        XCTAssertNil(harness.model.copyCard)
        XCTAssertEqual(harness.model.banner, banner)
        XCTAssertEqual(harness.model.query, "alpha")
        XCTAssertEqual(harness.model.scope, .chats)
        XCTAssertEqual(harness.dismissed, 0)
    }

    func testCopyCardNoteCapacityBudgetsAllNotesGroupRows() {
        let item = Self.twoPreviewItems()[0]
        let card = RefsCopyCard(
            token: 1, item: item, absolutePDFPath: nil, pdfExists: false,
            notes: .loaded(
                RefsShowRow(
                    path: item.id,
                    annotations: [
                        RefsShowAnnotation(kind: "highlight", comment: "One"),
                        RefsShowAnnotation(kind: "note", comment: "Standalone"),
                    ])),
            noteCapacity: 0
        )

        XCTAssertNotNil(card.catalog.row(for: .allNotes))
        XCTAssertNotNil(card.catalog.row(for: .highlightPicker))
        XCTAssertEqual(RefsPanelView.copyCardNoteCapacity(for: card, height: 300), 1)
    }

    func testCopyCardPickerWindowSizeShrinksWhenCodePickerIsOpen() throws {
        var card = RefsCopyCard(
            token: 1,
            item: Self.codeItem(),
            absolutePDFPath: nil,
            pdfExists: false,
            notes: .unavailable,
            noteCapacity: 0,
            pickerWindowSize: 9,
            pickerGroupHeaderHeight: RefsCopyCardLayout.pickerGroupHeaderHeight,
            pickerRowHeight: Double(RefsVisualTokens.copyCardPickerRowHeight),
            code: .loaded(try Self.codeResponse()),
            highlightedPage: 7
        )
        _ = card.handle(.key(.codePicker))
        XCTAssertNotNil(card.codePicker)
        let height: CGFloat = 480
        let highlightSize = RefsCopyCardLayout.highlightWindowSize(
            cardHeight: Double(height),
            metrics: RefsVisualTokens.copyCardMetrics,
            rowHeight: Double(RefsVisualTokens.copyCardPickerRowHeight),
            footerHeight: Double(RefsVisualTokens.copyCardPickerScopeLineHeight)
        )
        let codeSize = RefsPanelView.copyCardPickerWindowSize(
            for: card,
            size: CGSize(width: 480, height: height)
        )
        XCTAssertLessThan(codeSize, highlightSize)
        XCTAssertGreaterThanOrEqual(codeSize, 2)
        XCTAssertLessThanOrEqual(codeSize, 9)
    }

    func testCopyCardPickerWindowSizeIncludesLinkWellAtMeasuredCardWidth() throws {
        var card = RefsCopyCard(
            token: 2,
            item: Self.codeItem(),
            absolutePDFPath: nil,
            pdfExists: false,
            notes: .unavailable,
            noteCapacity: 0,
            pickerWindowSize: 9,
            pickerGroupHeaderHeight: RefsCopyCardLayout.pickerGroupHeaderHeight,
            pickerRowHeight: Double(RefsVisualTokens.copyCardPickerRowHeight),
            links: .loaded(try Self.linksResponse()),
            highlightedPage: 7
        )
        _ = card.handle(.key(.linkPicker))
        let size = CGSize(width: 480, height: 480)
        let highlightSize = RefsCopyCardLayout.highlightWindowSize(
            cardHeight: Double(size.height),
            metrics: RefsVisualTokens.copyCardMetrics,
            rowHeight: Double(RefsVisualTokens.copyCardPickerRowHeight),
            footerHeight: Double(RefsVisualTokens.copyCardPickerScopeLineHeight)
        )
        let linkSize = RefsPanelView.copyCardPickerWindowSize(for: card, size: size)
        XCTAssertLessThan(linkSize, highlightSize)
        XCTAssertGreaterThanOrEqual(linkSize, 2)
        XCTAssertLessThanOrEqual(linkSize, 9)
    }

    func testOpenCopyCardFetchesCodeWhenSourceMarkdownIsPresent() async throws {
        let path = "ref/chat/example.md"
        let fetcher = FakeRefsFetcher()
        fetcher.codeDelayNanoseconds = 80_000_000
        fetcher.codeResponse = try Self.codeResponse(path: path)
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "example", sourceMarkdown: ".bob/ref-sources/chat/example--abc123/source.md")]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        XCTAssertTrue(harness.model.perform(.select(id: path)))
        XCTAssertTrue(harness.model.perform(.showCopyEntry(.code)))
        XCTAssertEqual(harness.model.copyCard?.code, .loading)
        XCTAssertEqual(harness.model.copyCard?.pending, .codePicker)
        XCTAssertEqual(
            harness.model.copyCard?.rows.first { $0.key == .codePicker }?.preview,
            "Loading code…"
        )
        await harness.waitForModel {
            if case .loaded = $0.copyCard?.code { return true }
            return false
        }
        XCTAssertEqual(fetcher.codePaths, [path])
        XCTAssertNotNil(harness.model.copyCard?.catalog.row(for: .codePicker))
        XCTAssertNotNil(harness.model.copyCard?.catalog.row(for: .sourceMarkdown))
    }

    func testOpenCopyCardSkipsCodeWhenNoSourceMarkdown() async throws {
        let path = "ref/chat/alpha.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1, refs: [Self.renameRecord(path: path, stem: "alpha")])
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.openCopyCard()
        XCTAssertEqual(harness.model.copyCard?.code, .notRequested)
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(fetcher.codePaths, [])
        XCTAssertNil(harness.model.copyCard?.catalog.row(for: .codePicker))
    }

    func testCloseCopyCardCancelsCodeFetch() async throws {
        let path = "ref/chat/example.md"
        let fetcher = FakeRefsFetcher()
        fetcher.codeDelayNanoseconds = 2_000_000_000
        fetcher.codeResponse = try Self.codeResponse(path: path)
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "example", sourceMarkdown: ".bob/src.md")]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.openCopyCard()
        XCTAssertEqual(harness.model.copyCard?.code, .loading)
        harness.model.panelDidHide()
        XCTAssertNil(harness.model.copyCard)
        try? await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertNil(harness.model.copyCard)
    }

    func testCopyCardFreezesHighlightedPageFromCurrentTab() async throws {
        let path = "ref/chat/example.md"
        let fetcher = FakeRefsFetcher()
        fetcher.codeResponse = try Self.codeResponse(path: path)
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "example", sourceMarkdown: ".bob/src.md")]
        )
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeRenameHarness(fetcher: fetcher, tabsReader: reader)
        await harness.waitForSnapshot(ids: [path])
        let item = try XCTUnwrap(harness.library.items.first)
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot([item], vault: harness.vault, frontmost: true, pageNumber: 7)
            )
        )
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        harness.model.openCopyCard()
        XCTAssertEqual(harness.model.copyCard?.highlightedPage, 7)
    }

    func testQueuedCodeKeyCopiesFirstBlockWhenCatalogReturnsWithoutPage() async throws {
        let path = "ref/chat/example.md"
        let fetcher = FakeRefsFetcher()
        fetcher.codeDelayNanoseconds = 80_000_000
        fetcher.codeResponse = try Self.codeResponse(path: path)
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "example", sourceMarkdown: ".bob/src.md")]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        var completions: [RefsCopyRow] = []
        harness.model.copyCompletion = { completions.append($0) }
        harness.model.openCopyCard()
        XCTAssertNil(harness.model.copyCard?.highlightedPage)
        harness.model.handleCopyCardKey(characters: "c", keyCode: 8, modifiers: [])
        XCTAssertEqual(harness.model.copyCard?.pending, .codePicker)
        harness.model.handleCopyCardKey(characters: "\r", keyCode: 36, modifiers: [])
        await harness.waitForModel { $0.copyCard == nil && harness.pasteboard.strings.count == 1 }
        XCTAssertEqual(
            harness.pasteboard.strings.first,
            "build:\n\tswift build\n\tswift test"
        )
        XCTAssertEqual(completions.first?.confirmationTitle, "Copied makefile · 3 lines")
        XCTAssertEqual(completions.count, 1)
        XCTAssertEqual(harness.pasteboard.strings.count, 1)
        XCTAssertNil(harness.model.copyCard)
    }

    func testHighlightsCodeEntryAndBufferedReturnCopiesPageBlock() async throws {
        let path = "ref/chat/example.md"
        let fetcher = FakeRefsFetcher()
        fetcher.codeDelayNanoseconds = 80_000_000
        fetcher.codeResponse = try Self.codeResponse(path: path)
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "example", sourceMarkdown: ".bob/src.md")]
        )
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeRenameHarness(fetcher: fetcher, tabsReader: reader)
        await harness.waitForSnapshot(ids: [path])
        let item = try XCTUnwrap(harness.library.items.first)
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot([item], vault: harness.vault, frontmost: true, pageNumber: 7))
        )
        harness.model.prepareForPresentation(source: .highlightsCopy(.code))
        var completions: [RefsCopyRow] = []
        harness.model.copyCompletion = { completions.append($0) }
        harness.model.bufferPendingHighlightsCopyKey(
            characters: "\r",
            keyCode: 36,
            modifiers: []
        )
        await harness.waitForModel { $0.copyCard == nil && harness.pasteboard.strings.count == 1 }
        XCTAssertEqual(
            harness.pasteboard.strings.first,
            "refresh:\n  interval_ms: 250\n  jitter_ms: 40\n\ton_focus: true\n  backoff:\n    initial_ms: 80\n    max_ms: 4000\n    factor: 1.6\n  watchers:\n    - list\n    - plan\n    - show\n  debug: false\n  retries: 3"
        )
        XCTAssertEqual(completions.first?.confirmationTitle, "Copied yaml · 14 lines")
        XCTAssertEqual(completions.count, 1)
        XCTAssertEqual(harness.pasteboard.strings.count, 1)
        XCTAssertNil(harness.model.copyCard)
    }

    func testUnsupportedCodeFetchExplainsNewerBob() async throws {
        let path = "ref/chat/example.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "example", sourceMarkdown: ".bob/src.md")]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.openCopyCard()
        await harness.waitForModel { $0.copyCard?.code == .unsupported }
        harness.model.handleCopyCardKey(characters: "c", keyCode: 8, modifiers: [])
        XCTAssertEqual(
            harness.model.copyCard?.message?.text,
            "Code copy needs a newer bob"
        )
        XCTAssertNil(harness.model.copyCard?.catalog.row(for: .codePicker))
    }

    func testOpenCopyCardFetchesLinksBesideCode() async throws {
        let path = "ref/chat/example.md"
        let fetcher = FakeRefsFetcher()
        fetcher.codeResponse = try Self.codeResponse(path: path)
        fetcher.linksResponse = try Self.linksResponse(path: path)
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "example", sourceMarkdown: ".bob/src.md")]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        XCTAssertTrue(harness.model.perform(.showCopyEntry(.links)))
        XCTAssertEqual(harness.model.copyCard?.links, .loading)
        XCTAssertEqual(harness.model.copyCard?.pending, .linkPicker)
        await harness.waitForModel {
            if case .loaded = $0.copyCard?.links { return true }
            return false
        }
        XCTAssertEqual(fetcher.linksPaths, [path])
        XCTAssertEqual(fetcher.codePaths, [path])
        XCTAssertEqual(
            harness.model.copyCard?.rows.first { $0.key == .linkPicker }?.preview,
            "9 links · example.com, ai.google.dev, developers.openai.com"
        )
    }

    func testOpenCopyCardFetchesLinksWithOnPageCount() async throws {
        let path = "ref/chat/example.md"
        let fetcher = FakeRefsFetcher()
        fetcher.codeResponse = try Self.codeResponse(path: path)
        fetcher.linksResponse = try Self.linksResponse(path: path)
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "example", sourceMarkdown: ".bob/src.md")]
        )
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeRenameHarness(fetcher: fetcher, tabsReader: reader)
        await harness.waitForSnapshot(ids: [path])
        let item = try XCTUnwrap(harness.library.items.first)
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot([item], vault: harness.vault, frontmost: true, pageNumber: 7))
        )
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        harness.model.openCopyCard()
        await harness.waitForModel {
            if case .loaded = $0.copyCard?.links { return true }
            return false
        }
        XCTAssertEqual(
            harness.model.copyCard?.rows.first { $0.key == .linkPicker }?.preview,
            "9 links · ● 3 on this page · example.com, ai.google.dev, developers.openai.com"
        )
    }

    func testOpenCopyCardSkipsLinksWhenNoSourceMarkdown() async throws {
        let path = "ref/chat/alpha.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1, refs: [Self.renameRecord(path: path, stem: "alpha")])
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.openCopyCard()
        XCTAssertEqual(harness.model.copyCard?.links, .notRequested)
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(fetcher.linksPaths, [])
        XCTAssertNil(harness.model.copyCard?.catalog.row(for: .linkPicker))
    }

    func testCloseCopyCardCancelsLinksFetch() async throws {
        let path = "ref/chat/example.md"
        let fetcher = FakeRefsFetcher()
        fetcher.linksDelayNanoseconds = 2_000_000_000
        fetcher.linksResponse = try Self.linksResponse(path: path)
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "example", sourceMarkdown: ".bob/src.md")]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.openCopyCard()
        XCTAssertEqual(harness.model.copyCard?.links, .loading)
        harness.model.panelDidHide()
        XCTAssertNil(harness.model.copyCard)
        try? await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertNil(harness.model.copyCard)
    }

    func testHighlightsLinkEntryAndBufferedReturnCopiesPageLink() async throws {
        let path = "ref/chat/example.md"
        let fetcher = FakeRefsFetcher()
        fetcher.linksDelayNanoseconds = 80_000_000
        fetcher.linksResponse = try Self.linksResponse(path: path)
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "example", sourceMarkdown: ".bob/src.md")]
        )
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeRenameHarness(fetcher: fetcher, tabsReader: reader)
        await harness.waitForSnapshot(ids: [path])
        let item = try XCTUnwrap(harness.library.items.first)
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot([item], vault: harness.vault, frontmost: true, pageNumber: 7))
        )
        harness.model.prepareForPresentation(source: .highlightsCopy(.links))
        var completions: [RefsCopyRow] = []
        harness.model.copyCompletion = { completions.append($0) }
        harness.model.bufferPendingHighlightsCopyKey(
            characters: "\r",
            keyCode: 36,
            modifiers: []
        )
        await harness.waitForModel { $0.copyCard == nil && harness.pasteboard.strings.count == 1 }
        XCTAssertEqual(
            harness.pasteboard.strings.first,
            "https://ai.google.dev/gemini-api/docs/imagen"
        )
        XCTAssertEqual(completions.first?.confirmationTitle, "Copied link · ai.google.dev")
        XCTAssertEqual(completions.count, 1)
        XCTAssertNil(harness.model.copyCard)
    }

    func testShiftDigitOpensLinkWithoutCopying() async throws {
        let harness = try await makeLinkPickerHarness()
        var completions: [RefsCopyRow] = []
        harness.model.copyCompletion = { completions.append($0) }

        harness.model.handleCopyCardKey(characters: "@", keyCode: 19, modifiers: [.shift])

        await harness.waitForModel { _ in harness.opener.defaultAppOpens.count == 1 }
        XCTAssertEqual(
            harness.opener.defaultAppOpens.first?.absoluteString,
            "https://ai.google.dev/gemini-api/docs/imagen"
        )
        XCTAssertEqual(harness.pasteboard.strings, [])
        XCTAssertEqual(completions, [])
        XCTAssertNil(harness.model.copyCard)
        XCTAssertEqual(harness.dismissed, 1)
        XCTAssertFalse(harness.model.copyLinkOpenActive)
    }

    func testBufferedHighlightsShiftReturnOpensPageLink() async throws {
        let path = "ref/chat/example.md"
        let fetcher = FakeRefsFetcher()
        fetcher.linksDelayNanoseconds = 80_000_000
        fetcher.linksResponse = try Self.linksResponse(path: path)
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "example", sourceMarkdown: ".bob/src.md")]
        )
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeRenameHarness(fetcher: fetcher, tabsReader: reader)
        harness.model.panelDismisser = { [weak harness] in harness?.dismissed += 1 }
        await harness.waitForSnapshot(ids: [path])
        let item = try XCTUnwrap(harness.library.items.first)
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot([item], vault: harness.vault, frontmost: true, pageNumber: 7))
        )
        harness.model.prepareForPresentation(source: .highlightsCopy(.links))
        var completions: [RefsCopyRow] = []
        harness.model.copyCompletion = { completions.append($0) }
        harness.model.bufferPendingHighlightsCopyKey(
            characters: "\r",
            keyCode: 36,
            modifiers: [.shift]
        )

        await harness.waitForModel { _ in harness.opener.defaultAppOpens.count == 1 }
        XCTAssertEqual(
            harness.opener.defaultAppOpens.first?.absoluteString,
            "https://ai.google.dev/gemini-api/docs/imagen"
        )
        XCTAssertEqual(harness.pasteboard.strings, [])
        XCTAssertEqual(completions, [])
        XCTAssertNil(harness.model.copyCard)
        XCTAssertEqual(harness.dismissed, 1)
    }

    func testLinkOpenFailureReturnsPanelWithCopyDiagnosticOnly() async throws {
        let harness = try await makeLinkPickerHarness()
        harness.model.panelRepresenter = { [weak harness] in harness?.represented += 1 }
        harness.opener.defaultAppError = NSError(
            domain: "RefsPanelModelTests",
            code: 4,
            userInfo: [NSLocalizedDescriptionKey: "browser-unavailable"]
        )

        harness.model.handleCopyCardKey(characters: "\r", keyCode: 36, modifiers: [.shift])

        await harness.waitForModel {
            $0.banner?.message.contains("Couldn’t open the developers.openai.com link.") == true
        }
        XCTAssertEqual(
            harness.opener.defaultAppOpens.map(\.absoluteString),
            ["https://developers.openai.com/docs/image-generation"]
        )
        XCTAssertEqual(harness.represented, 1)
        XCTAssertTrue(
            harness.model.banner?.message.contains("Couldn’t open the developers.openai.com link.")
                == true
        )
        XCTAssertTrue(harness.model.banner?.message.contains("browser-unavailable") == true)
        XCTAssertEqual(harness.model.banner?.actions, [.copyDiagnostic])
        XCTAssertEqual(harness.pasteboard.strings, [])
    }

    func testShiftClickOpenStateAndVoiceOverOpenAction() async throws {
        let shiftClick = try await makeLinkPickerHarness()
        shiftClick.model.updateCopyModifiers([.shift])
        XCTAssertTrue(shiftClick.model.copyLinkOpenActive)
        shiftClick.model.copyCardPickerRowTapped(2)
        await shiftClick.waitForModel { _ in shiftClick.opener.defaultAppOpens.count == 1 }
        XCTAssertEqual(
            shiftClick.opener.defaultAppOpens.first?.absoluteString,
            "https://ai.google.dev/gemini-api/docs/imagen"
        )
        XCTAssertFalse(shiftClick.model.copyLinkOpenActive)

        let voiceOver = try await makeLinkPickerHarness()
        voiceOver.model.copyCardPickerRowOpenRequested(2)
        XCTAssertEqual(voiceOver.opener.defaultAppOpens.count, 1)
        XCTAssertNil(voiceOver.model.copyCard)

        let plainCard = try await makeLinkPickerHarness(openPicker: false)
        plainCard.model.copyCardPickerRowOpenRequested(2)
        XCTAssertTrue(plainCard.opener.defaultAppOpens.isEmpty)
        XCTAssertNotNil(plainCard.model.copyCard)

        let copyClick = try await makeLinkPickerHarness()
        copyClick.model.updateCopyModifiers([])
        copyClick.model.copyCardPickerRowTapped(2)
        XCTAssertEqual(
            copyClick.pasteboard.strings,
            ["https://ai.google.dev/gemini-api/docs/imagen"]
        )
        XCTAssertTrue(copyClick.opener.defaultAppOpens.isEmpty)
    }

    func testUnsupportedLinksFetchExplainsNewerBob() async throws {
        let path = "ref/chat/example.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "example", sourceMarkdown: ".bob/src.md")]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.openCopyCard()
        await harness.waitForModel { $0.copyCard?.links == .unsupported }
        harness.model.handleCopyCardKey(characters: "l", keyCode: 37, modifiers: [])
        XCTAssertEqual(
            harness.model.copyCard?.message?.text,
            "Link copy needs a newer bob"
        )
        XCTAssertNil(harness.model.copyCard?.catalog.row(for: .linkPicker))
    }

    func testCopyCardWriteFailureKeepsCardOpenAndEscapeClosesOnlyCard() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let item = Self.twoPreviewItems()[0]
        harness.model.installForPreviews(
            items: [item],
            signals: harness.model.signals,
            query: "",
            scope: .all,
            selectedID: item.id,
            banner: nil,
            refreshState: .idle
        )
        harness.pasteboard.failWrites = true
        var completions = 0
        harness.model.copyCompletion = { _ in completions += 1 }
        harness.model.openCopyCard()
        harness.model.handleCopyCardKey(
            characters: "w",
            keyCode: 13,
            modifiers: []
        )

        XCTAssertNotNil(harness.model.copyCard)
        XCTAssertEqual(
            harness.model.copyCard?.message?.text,
            "Couldn't copy — ↵ tries again"
        )
        XCTAssertEqual(harness.pasteboard.strings, [])
        XCTAssertEqual(completions, 0)
        let dismissedBefore = harness.dismissed
        harness.model.handleCopyCardKey(
            characters: nil,
            keyCode: 53,
            modifiers: []
        )
        XCTAssertNil(harness.model.copyCard)
        XCTAssertEqual(harness.dismissed, dismissedBefore)
    }

    func testCopyCardIsRevokedByHideAndSelectionChange() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let items = Self.twoPreviewItems()
        harness.model.installForPreviews(
            items: items,
            signals: harness.model.signals,
            query: "",
            scope: .all,
            selectedID: items[0].id,
            banner: nil,
            refreshState: .idle
        )
        harness.model.openCopyCard()
        harness.model.handleCopyCardKey(
            characters: "1",
            keyCode: 18,
            modifiers: []
        )
        XCTAssertEqual(harness.model.copyCard?.pending, .note(1))

        harness.model.panelDidHide()
        XCTAssertNil(harness.model.copyCard)
        harness.model.openCopyCard()

        harness.model.handleCopyCardKey(
            characters: "1",
            keyCode: 18,
            modifiers: []
        )
        harness.model.prepareForPresentation()
        XCTAssertNil(harness.model.copyCard)

        harness.model.installForPreviews(
            items: items,
            signals: harness.model.signals,
            query: "",
            scope: .all,
            selectedID: items[0].id,
            banner: nil,
            refreshState: .idle
        )
        harness.model.openCopyCard()
        XCTAssertTrue(harness.model.perform(.select(id: items[1].id)))
        XCTAssertNil(harness.model.copyCard)
    }

    func testControllerConsumesCardKeysAndCopiesTheRequestedRow() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let item = Self.twoPreviewItems()[0]
        harness.model.installForPreviews(
            items: [item],
            signals: harness.model.signals,
            query: "",
            scope: .all,
            selectedID: item.id,
            banner: nil,
            refreshState: .idle
        )
        harness.model.openCopyCard()
        // Keep the test focused on event routing; the live controller's
        // copy callback is covered by the app's HUD path.
        harness.model.copyCompletion = { _ in }
        let controller = RefsPanelController(model: harness.model)
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: "w",
                charactersIgnoringModifiers: "w",
                isARepeat: false,
                keyCode: 13
            ))

        XCTAssertNil(controller.processKeyEvent(event))
        XCTAssertEqual(harness.pasteboard.strings, ["[[ref/chat/alpha]]"])
    }

    func testCopyAlternatesSeedFlagsClickAndResetOnHide() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        let item = try XCTUnwrap(harness.model.selectedItem)
        harness.model.openCopyCard(optionHeld: true)
        XCTAssertTrue(harness.model.copyAlternatesActive)
        let card = try XCTUnwrap(harness.model.copyCard)
        let row = try XCTUnwrap(card.catalog.row(for: .wikiLink))
        let keys = card.rows.map(\.key)
        harness.model.updateCopyModifiers([])
        XCTAssertFalse(harness.model.copyAlternatesActive)
        harness.model.updateCopyModifiers([.option, .shift])
        XCTAssertEqual(harness.model.copyCard?.rows.map(\.key), keys)
        XCTAssertEqual(harness.model.copyCard?.selectedKey, card.selectedKey)
        var copied: RefsCopyRow?
        harness.model.copyCompletion = { copied = $0 }
        harness.model.copyCardRowTapped(row)
        XCTAssertEqual(copied, row.resolved(alternate: true))
        XCTAssertEqual(
            harness.pasteboard.strings,
            [RefsCopyFormat.titledWikiLink(link: item.link, title: item.rawTitle)])
        XCTAssertFalse(harness.model.copyAlternatesActive)
        harness.model.updateCopyModifiers(.option)
        XCTAssertFalse(harness.model.copyAlternatesActive)
        harness.model.openCopyCard(optionHeld: true)
        harness.model.panelDidHide()
        XCTAssertFalse(harness.model.copyAlternatesActive)
    }

    func testControllerFlagsAreGatedAndFailedAlternateRetriesAfterRelease() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.openCopyCard(optionHeld: false)
        let controller = RefsPanelController(model: harness.model)
        // No key panel: a flags event must pass through without changing the model.
        let flags = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .flagsChanged, location: .zero, modifierFlags: .option,
                timestamp: 0, windowNumber: 0, context: nil,
                characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 58
            ))
        XCTAssertTrue(controller.handleKeyDown(flags) === flags)
        XCTAssertFalse(harness.model.copyAlternatesActive)
        XCTAssertTrue(controller.processKeyEvent(flags) === flags)
        XCTAssertTrue(harness.model.copyAlternatesActive)
        let row = try XCTUnwrap(harness.model.copyCard?.catalog.row(for: .wikiLink))
        harness.pasteboard.failWrites = true
        harness.model.handleCopyCardKey(characters: "w", keyCode: 13, modifiers: .option)
        harness.model.updateCopyModifiers([])
        harness.pasteboard.failWrites = false
        var copied: RefsCopyRow?
        harness.model.copyCompletion = { copied = $0 }
        harness.model.handleCopyCardKey(characters: nil, keyCode: 36, modifiers: [])
        XCTAssertEqual(copied, row.resolved(alternate: true))
        XCTAssertEqual(harness.pasteboard.strings.count, 1)
        XCTAssertNil(harness.model.copyCard)
    }

    func testFlagsChangedWhileCopyCardIsClosedDoesNotPublish() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let controller = RefsPanelController(model: harness.model)
        var published = 0
        let subscription = harness.model.objectWillChange.sink { published += 1 }
        let flags = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .flagsChanged, location: .zero, modifierFlags: .option,
                timestamp: 0, windowNumber: 0, context: nil,
                characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 58
            ))

        XCTAssertTrue(controller.processKeyEvent(flags) === flags)
        XCTAssertEqual(published, 0)
        withExtendedLifetime(subscription) {}
    }

    func testOptionPickerClickCopiesQuote() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        let item = try XCTUnwrap(harness.model.selectedItem)
        harness.model.inspectorLoader.installShowRowForPreviews(
            RefsShowRow(
                path: item.id,
                annotations: [
                    RefsShowAnnotation(
                        kind: "highlight", quote: "Raw\nquote", comment: "My comment")
                ]), for: item
        )
        harness.model.openCopyCard(optionHeld: false)
        harness.model.handleCopyCardKey(characters: "h", keyCode: 4, modifiers: [])
        harness.model.updateCopyModifiers(.option)
        harness.model.copyCardPickerRowTapped(1)
        XCTAssertEqual(harness.pasteboard.strings, ["Raw\nquote"])
    }

    func testCardFreezesResolvedNoteAndExistingNarrationPaths() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let item = RefItem(
            id: "ref/chat/alpha.md", link: "[[ref/chat/alpha]]", rawTitle: "Alpha",
            stem: "alpha", kind: .chat, state: .ready, isBlocked: false,
            pdfPath: "lib/alpha.pdf", audioPath: "lib/alpha.m4a"
        )
        harness.model.installForPreviews(
            items: [item], signals: harness.model.signals, query: "", scope: .all,
            selectedID: item.id, banner: nil, refreshState: .idle
        )
        let pdf = harness.vault.appendingPathComponent(item.pdfPath)
        let audio = harness.vault.appendingPathComponent("lib/alpha.m4a")
        try Data("pdf".utf8).write(to: pdf)
        harness.model.openCopyCard(optionHeld: false)
        XCTAssertNil(harness.model.copyCard?.catalog.row(for: .pdfFile)?.alternate)
        try Data("audio".utf8).write(to: audio)
        // Late filesystem changes do not change the frozen card.
        XCTAssertNil(harness.model.copyCard?.catalog.row(for: .pdfFile)?.alternate)
        harness.model.openCopyCard(optionHeld: true)
        let card = try XCTUnwrap(harness.model.copyCard)
        XCTAssertEqual(
            card.catalog.row(for: .notePath)?.alternate?.payload,
            .text(
                RefsCopyFormat.abbreviatedPath(
                    harness.vault.appendingPathComponent(item.id).path,
                    homeDirectoryPath: FileManager.default.homeDirectoryForCurrentUser.path)))
        XCTAssertEqual(
            card.catalog.row(for: .obsidianLink)?.payload,
            ObsidianOpenURL.url(forAbsolutePath: harness.vault.appendingPathComponent(item.id).path)
                .map { .text($0.absoluteString) })
        XCTAssertEqual(
            card.catalog.row(for: .pdfPath)?.payload,
            .text(
                RefsCopyFormat.abbreviatedPath(
                    pdf.path,
                    homeDirectoryPath: FileManager.default.homeDirectoryForCurrentUser.path)))
        XCTAssertEqual(card.catalog.row(for: .pdfFile)?.alternate?.payload, .fileURL(audio))
        try FileManager.default.removeItem(at: audio)
        var copies = 0
        harness.model.copyCompletion = { _ in copies += 1 }
        harness.model.handleCopyCardKey(characters: "f", keyCode: 3, modifiers: .option)
        XCTAssertEqual(copies, 0)
        XCTAssertTrue(harness.model.copyCard?.message?.isError == true)
        XCTAssertNotNil(harness.model.copyCard)
    }

    func testCopyCardHOpensPickerAndEscapeReturnsToCard() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let item = Self.twoPreviewItems()[0]
        harness.model.installForPreviews(
            items: [item],
            signals: harness.model.signals,
            query: "",
            scope: .all,
            selectedID: item.id,
            banner: nil,
            refreshState: .idle
        )
        harness.model.inspectorLoader.installShowRowForPreviews(
            RefsShowRow(path: item.id, annotations: Self.pickerAnnotations()),
            for: item
        )
        harness.model.openCopyCard()

        harness.model.handleCopyCardKey(characters: "h", keyCode: 4, modifiers: [])
        XCTAssertEqual(harness.model.copyCard?.highlightPicker?.entries.count, 3)
        XCTAssertNotNil(harness.model.copyCard)

        harness.model.handleCopyCardKey(characters: nil, keyCode: 53, modifiers: [])
        XCTAssertNil(harness.model.copyCard?.highlightPicker)
        XCTAssertNotNil(harness.model.copyCard)
        XCTAssertEqual(harness.pasteboard.strings, [])
    }

    func testCopyCardPickerDigitAndAllCopy() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let item = Self.twoPreviewItems()[0]
        harness.model.installForPreviews(
            items: [item],
            signals: harness.model.signals,
            query: "",
            scope: .all,
            selectedID: item.id,
            banner: nil,
            refreshState: .idle
        )
        harness.model.inspectorLoader.installShowRowForPreviews(
            RefsShowRow(path: item.id, annotations: Self.pickerAnnotations()),
            for: item
        )
        var completions: [RefsCopyRow] = []
        harness.model.copyCompletion = { completions.append($0) }
        harness.model.openCopyCard()
        harness.model.handleCopyCardKey(characters: "h", keyCode: 4, modifiers: [])
        harness.model.handleCopyCardKey(characters: "1", keyCode: 18, modifiers: [])

        XCTAssertEqual(completions.map(\.confirmationTitle), ["Copied Highlight · p. 11"])
        XCTAssertEqual(harness.pasteboard.strings.count, 1)
        XCTAssertTrue(
            harness.pasteboard.strings.first?.contains("> Uncommented quote") == true
        )
        XCTAssertNil(harness.model.copyCard)

        harness.model.installForPreviews(
            items: [item],
            signals: harness.model.signals,
            query: "",
            scope: .all,
            selectedID: item.id,
            banner: nil,
            refreshState: .idle
        )
        harness.model.inspectorLoader.installShowRowForPreviews(
            RefsShowRow(path: item.id, annotations: Self.pickerAnnotations()),
            for: item
        )
        completions = []
        harness.model.copyCompletion = { completions.append($0) }
        harness.model.openCopyCard()
        harness.model.handleCopyCardKey(characters: "h", keyCode: 4, modifiers: [])
        harness.model.handleCopyCardKey(characters: "a", keyCode: 0, modifiers: [])

        XCTAssertEqual(completions.map(\.confirmationTitle), ["Copied 3 Highlights"])
        XCTAssertEqual(harness.pasteboard.strings.count, 2)
        XCTAssertTrue(
            harness.pasteboard.strings.dropFirst().first?.contains("Note: Standalone") == true
        )
        XCTAssertTrue(
            harness.pasteboard.strings.dropFirst().first?.contains("Comment: Keep this") == true
        )
        XCTAssertNil(harness.model.copyCard)
    }

    func testQueryEditRanksAndSelectsFirst() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()

        harness.model.query = "reading"
        harness.model.queryDidChange()

        guard case .search = harness.model.listing.mode else {
            XCTFail("expected search mode")
            return
        }
        XCTAssertEqual(harness.model.selectedID, harness.model.listing.orderedIDs.first)
        XCTAssertEqual(harness.model.selectedID, "ref/chat/small_reading.md")
    }

    func testScopeFiltersAndSelectsFirst() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()

        XCTAssertTrue(harness.model.perform(.setScope(.chats)))
        XCTAssertEqual(harness.model.listing.orderedIDs, ["ref/chat/small_reading.md"])
        XCTAssertEqual(harness.model.selectedID, "ref/chat/small_reading.md")
    }

    func testPresentedRefreshUpdatesContentWithoutReordering() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        let before = harness.model.listing.orderedIDs
        XCTAssertTrue(before.contains("ref/papers/small_ready.md"))

        XCTAssertTrue(harness.model.perform(.select(id: "ref/papers/small_ready.md")))
        try harness.retireFixtureRow(path: "ref/papers/small_ready.md")
        harness.library.refresh(reason: .manual)
        await harness.waitForSnapshot(ids: Set(before).subtracting(["ref/papers/small_ready.md"]))

        await harness.waitForModel { model in
            model.unavailableIDs.contains("ref/papers/small_ready.md")
        }
        // A vanished id keeps its index in the frozen listing, marked
        // unavailable (§5.5); a fresh listing drops it.
        XCTAssertEqual(harness.model.listing.orderedIDs, before)
        XCTAssertTrue(
            harness.model.listing.unavailableIDs.contains(
                "ref/papers/small_ready.md"
            )
        )
        XCTAssertEqual(harness.model.selectedID, "ref/papers/small_ready.md")

        let dismissedBefore = harness.dismissed
        XCTAssertTrue(harness.model.perform(.open(.highlights)))
        XCTAssertEqual(harness.dismissed, dismissedBefore)
        XCTAssertTrue(harness.opener.highlightsOpens.isEmpty)
        XCTAssertNotNil(harness.model.banner)
    }

    func testOpenHidesDispatchesAndRecords() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        XCTAssertTrue(harness.model.perform(.select(id: "ref/chat/small_reading.md")))

        XCTAssertTrue(harness.model.perform(.open(.highlights)))

        XCTAssertEqual(harness.dismissed, 1)
        XCTAssertEqual(harness.opener.highlightsOpens.count, 1)
        XCTAssertEqual(
            harness.opener.highlightsOpens.first?.pdf.path,
            harness.vault.appendingPathComponent("lib/chat/small_reading.pdf").path
        )
        XCTAssertEqual(harness.opener.highlightsOpens.first?.app, harness.highlightsURL)
        await harness.waitForOpens(id: "ref/chat/small_reading.md", count: 1)
        XCTAssertNil(harness.model.banner)
    }

    func testTypingInSearchFieldReachesModel() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()

        // The field exactly as the search bar wires it: typing must set
        // the query before the re-rank, or the next update wipes it.
        let field = RefsSearchBar(model: harness.model).makeFilterField()
        let coordinator = field.makeCoordinator()
        coordinator.controlTextDidChange(
            Notification(
                name: NSControl.textDidChangeNotification,
                object: NSTextField(string: "omni")
            )
        )

        XCTAssertEqual(harness.model.query, "omni")
        guard case .search = harness.model.listing.mode else {
            XCTFail("expected search mode after typing")
            return
        }
    }

    func testHighlightsErrorRepresentsWithBannerAndKeepsQuery() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.query = "reading"
        harness.model.queryDidChange()
        harness.opener.highlightsError = NSError(
            domain: "RefsPanelModelTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "busy"]
        )

        XCTAssertTrue(harness.model.perform(.open(.highlights)))

        XCTAssertEqual(harness.dismissed, 1)
        await harness.waitForModel { $0.banner != nil }
        // The error re-shows through the representer, which keeps the
        // query, scope, frozen listing, selection, and pending open; the
        // plain presenter (a full reset) must not run.
        XCTAssertEqual(harness.represented, 1)
        XCTAssertEqual(harness.presented, 0)
        XCTAssertEqual(harness.model.query, "reading")
        XCTAssertEqual(harness.model.selectedID, "ref/chat/small_reading.md")
        XCTAssertTrue(harness.model.banner?.message.contains("busy") ?? false)
        XCTAssertEqual(harness.model.banner?.actions, [.tryAgain, .openInDefaultApp])
        XCTAssertEqual(harness.library.signals.opens.count("ref/chat/small_reading.md"), 0)

        // Try Again re-dispatches the surviving pending open.
        harness.model.performBannerAction(.tryAgain)
        XCTAssertEqual(harness.opener.highlightsOpens.count, 2)
    }

    func testDefaultAppErrorRepresentsAndTryAgainRedispatches() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.query = "reading"
        harness.model.queryDidChange()
        harness.opener.defaultAppError = NSError(
            domain: "RefsPanelModelTests",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "copy-me-busy"]
        )
        XCTAssertTrue(harness.model.perform(.select(id: "ref/chat/small_reading.md")))

        XCTAssertTrue(harness.model.perform(.open(.defaultApp)))

        XCTAssertEqual(harness.dismissed, 1)
        await harness.waitForModel { $0.banner != nil }
        XCTAssertEqual(harness.represented, 1)
        XCTAssertEqual(harness.presented, 0)
        XCTAssertEqual(harness.model.query, "reading")
        XCTAssertEqual(harness.model.selectedID, "ref/chat/small_reading.md")
        XCTAssertTrue(harness.model.banner?.message.contains("copy-me-busy") ?? false)
        XCTAssertEqual(harness.model.banner?.actions, [.tryAgain, .copyDiagnostic])

        harness.model.performBannerAction(.tryAgain)
        XCTAssertEqual(harness.opener.defaultAppOpens.count, 2)

        harness.model.performBannerAction(.copyDiagnostic)
        XCTAssertEqual(harness.pasteboard.strings.count, 1)
        XCTAssertTrue(
            harness.pasteboard.strings.first?.contains("copy-me-busy") == true
        )
    }

    func testUnavailableRowKeepsTitleRefusesOpensAndKeepsNavigation() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        let before = harness.model.listing.orderedIDs
        let vanished = "ref/papers/small_ready.md"
        XCTAssertTrue(before.contains(vanished))
        let vanishedIndex = before.firstIndex(of: vanished)!

        XCTAssertTrue(harness.model.perform(.select(id: vanished)))
        try harness.retireFixtureRow(path: vanished)
        harness.library.refresh(reason: .manual)
        await harness.waitForModel { $0.unavailableIDs.contains(vanished) }

        // The vanished id keeps its index with its last known title.
        XCTAssertEqual(harness.model.listing.orderedIDs, before)
        let content = try XCTUnwrap(harness.model.rowContent(for: vanished))
        XCTAssertTrue(content.isUnavailable)
        XCTAssertEqual(content.title, "Small Ready Paper")
        XCTAssertEqual(content.caption, "No longer in your library")

        // Every open target refuses with the message and opens nothing.
        for target in [RefsOpenTarget.highlights, .note, .task, .reveal, .defaultApp, .sourceURL] {
            XCTAssertTrue(harness.model.perform(.open(target)))
        }
        XCTAssertTrue(harness.model.perform(.activate(id: vanished)))
        XCTAssertTrue(harness.opener.highlightsOpens.isEmpty)
        XCTAssertTrue(harness.opener.noteOpens.isEmpty)
        XCTAssertTrue(harness.opener.taskOpens.isEmpty)
        XCTAssertTrue(harness.opener.reveals.isEmpty)
        XCTAssertTrue(harness.opener.defaultAppOpens.isEmpty)
        XCTAssertEqual(harness.dismissed, 0)
        XCTAssertTrue(
            harness.model.banner?.message.contains("no longer in your library") ?? false
        )

        // Navigation keeps the selection, and down moves to the next row.
        XCTAssertEqual(harness.model.selectedID, vanished)
        XCTAssertTrue(harness.model.perform(.move(.next)))
        XCTAssertEqual(
            harness.model.selectedID,
            before[(vanishedIndex + 1) % before.count]
        )
    }

    func testRefreshReordersFromNewDataKeepingSelection() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        let kept = "ref/chat/small_reading.md"
        XCTAssertTrue(harness.model.perform(.select(id: kept)))
        let bumped = "ref/papers/small_ready.md"
        let beforeIndex = harness.model.listing.orderedIDs.firstIndex(of: bumped)!
        XCTAssertGreaterThan(beforeIndex, 0)
        await harness.waitForModel { _ in
            harness.library.items.contains { $0.id == "ref/blogs/small_opened.md" && $0.added != nil }
        }

        // New data: the paper was added today, so it joins NEW.
        try harness.serveAddedVariant(path: bumped, added: todayDateString())
        harness.model.perform(.refresh)
        await harness.waitForModel { $0.listing.orderedIDs.first == bumped }

        XCTAssertEqual(harness.model.selectedID, kept)
        XCTAssertTrue(harness.model.unavailableIDs.isEmpty)
    }

    func testOpenRefreshesTodayWithoutRefreshingSnapshot() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        var current = Date()
        let harness = try makeHarness(
            environment: ["FAKE_BOB_RECORD_PATH": recordURL.path],
            now: { current }
        )
        await harness.waitForSnapshot()
        await harness.waitForModel { _ in
            harness.library.signals.today.taskEntries.count == 4
        }
        // Settle the `-g` lane before the baseline, so no late git-date
        // call can land between the counts below.
        await harness.waitForModel { _ in
            harness.library.items.contains {
                $0.id == "ref/blogs/small_opened.md" && $0.added != nil
            }
        }
        let listsBefore = argvCount(recordURL, prefix: "argv=ref list")
        let plansBefore = argvCount(recordURL, prefix: "argv=plan -f json")
        let snapshotBefore = harness.library.snapshotRefreshGeneration
        let todayBefore = harness.library.todayRefreshGeneration

        // 1. A first open starts one Today refresh while a fresh snapshot is reused.
        harness.model.refreshForOpen()
        await harness.waitForModel { _ in
            harness.library.todayRefreshGeneration == todayBefore + 1
        }
        XCTAssertEqual(argvCount(recordURL, prefix: "argv=plan -f json"), plansBefore + 1)
        XCTAssertEqual(argvCount(recordURL, prefix: "argv=ref list"), listsBefore)
        XCTAssertEqual(harness.library.snapshotRefreshGeneration, snapshotBefore)

        // 2. A second open inside five seconds adds no Today process or snapshot pass.
        current = current.addingTimeInterval(2)
        harness.model.refreshForOpen()
        try? await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertEqual(argvCount(recordURL, prefix: "argv=plan -f json"), plansBefore + 1)
        XCTAssertEqual(argvCount(recordURL, prefix: "argv=ref list"), listsBefore)
        XCTAssertEqual(harness.library.todayRefreshGeneration, todayBefore + 1)
        XCTAssertEqual(harness.library.snapshotRefreshGeneration, snapshotBefore)

        // 3. Advancing the clock to the boundary permits another Today refresh,
        // still reusing the fresh snapshot.
        current = current.addingTimeInterval(RefsLibrary.pullThrottleInterval - 2)
        harness.model.refreshForOpen()
        await harness.waitForModel { _ in
            harness.library.todayRefreshGeneration == todayBefore + 2
        }
        XCTAssertEqual(argvCount(recordURL, prefix: "argv=plan -f json"), plansBefore + 2)
        XCTAssertEqual(argvCount(recordURL, prefix: "argv=ref list"), listsBefore)
        XCTAssertEqual(harness.library.snapshotRefreshGeneration, snapshotBefore)

        // 4. An explicit non-show Today refresh inside the window still runs.
        current = current.addingTimeInterval(1)
        harness.library.refreshToday(reason: .manual)
        await harness.waitForModel { _ in
            harness.library.todayRefreshGeneration == todayBefore + 3
        }
        XCTAssertEqual(argvCount(recordURL, prefix: "argv=plan -f json"), plansBefore + 3)
        XCTAssertEqual(argvCount(recordURL, prefix: "argv=ref list"), listsBefore)
    }

    func testCopyDiagnosticOnLoadFailedCopiesRefreshFailure() async throws {
        let harness = try makeHarness(environment: ["FAKE_BOB_EXIT": "1"])
        await harness.waitForModel { _ in
            if case .failed = harness.library.refreshState {
                return true
            }
            return false
        }

        harness.model.performBannerAction(.copyDiagnostic)

        guard case .failed(let message, _) = harness.library.refreshState else {
            XCTFail("expected a failed refresh")
            return
        }
        XCTAssertEqual(harness.pasteboard.strings, [message])
    }

    func testMissingPDFOpensNoteAndRecordsNothing() async throws {
        let harness = try makeHarness(missing: ["lib/chat/small_reading.pdf"])
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        XCTAssertTrue(harness.model.perform(.select(id: "ref/chat/small_reading.md")))

        XCTAssertTrue(harness.model.perform(.open(.highlights)))

        XCTAssertEqual(harness.opener.noteOpens.count, 1)
        XCTAssertTrue(harness.opener.highlightsOpens.isEmpty)
        XCTAssertEqual(harness.library.signals.opens.count("ref/chat/small_reading.md"), 0)
    }

    func testHighlightsNotFoundShowsBannerAndStays() async throws {
        let harness = try makeHarness(highlightsURL: nil)
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.query = "reading"
        harness.model.queryDidChange()

        XCTAssertTrue(harness.model.perform(.open(.highlights)))

        XCTAssertEqual(harness.dismissed, 0)
        XCTAssertNotNil(harness.model.banner)
        XCTAssertTrue(harness.model.banner?.message.contains("Highlights") ?? false)
        XCTAssertEqual(harness.model.banner?.actions, [.openInDefaultApp, .chooseHighlights])
        XCTAssertEqual(harness.model.query, "reading")
    }

    func testNoteAndRevealNeverRecord() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        XCTAssertTrue(harness.model.perform(.select(id: "ref/chat/small_reading.md")))

        XCTAssertTrue(harness.model.perform(.open(.note)))
        XCTAssertTrue(harness.model.perform(.open(.reveal)))

        XCTAssertEqual(harness.opener.noteOpens.count, 1)
        XCTAssertEqual(harness.opener.reveals.count, 1)
        XCTAssertEqual(harness.dismissed, 0)
        XCTAssertEqual(harness.library.signals.opens.count("ref/chat/small_reading.md"), 0)
    }

    private static func taskRecord(
        path: String,
        taskPath: String?,
        blockID: String? = "ref-attention"
    ) -> RefRecord {
        RefRecord(
            path: path,
            link: "[[\(path.replacingOccurrences(of: ".md", with: ""))]]",
            title: "Task row",
            refType: "blogs",
            status: "ready",
            readingState: "queued",
            task: taskPath.map {
                RefTask(
                    path: $0, blockID: blockID,
                    link: "[[sase#^ref-attention]]", mark: "*"
                )
            },
            sourcePDF: "lib/blogs/task_row.pdf"
        )
    }

    private func makeTaskHarness(
        records: [RefRecord]
    ) async throws -> Harness {
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: records)
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: Set(records.map(\.path)))
        harness.model.prepareForPresentation()
        return harness
    }

    func testTaskOpenOpensReadingTaskFile() async throws {
        let path = "ref/chat/task_row.md"
        let harness = try await makeTaskHarness(
            records: [Self.taskRecord(path: path, taskPath: "sase.md")]
        )
        XCTAssertTrue(harness.model.perform(.select(id: path)))

        XCTAssertTrue(harness.model.perform(.open(.task)))

        XCTAssertEqual(harness.opener.taskOpens.count, 1)
        XCTAssertEqual(
            harness.opener.taskOpens.first?.url,
            harness.vault.appendingPathComponent("sase.md")
        )
        XCTAssertEqual(harness.opener.taskOpens.first?.blockID, "ref-attention")
        XCTAssertTrue(harness.opener.noteOpens.isEmpty)
        XCTAssertEqual(harness.dismissed, 0)
        XCTAssertEqual(harness.library.signals.opens.count(path), 0)

        harness.model.performAction(.openTask)
        XCTAssertEqual(harness.opener.taskOpens.count, 2)
    }

    func testTaskOpenArchivedFile() async throws {
        let path = "ref/chat/task_row.md"
        let harness = try await makeTaskHarness(
            records: [Self.taskRecord(path: path, taskPath: "done/sase_done.md")]
        )
        XCTAssertTrue(harness.model.perform(.select(id: path)))
        XCTAssertTrue(harness.model.perform(.open(.task)))
        XCTAssertEqual(
            harness.opener.taskOpens.first?.url,
            harness.vault.appendingPathComponent("done/sase_done.md")
        )
        XCTAssertEqual(harness.dismissed, 0)
    }

    func testTaskOpenWithoutTaskBeepsAndOpensNothing() async throws {
        for taskPath: String? in [nil, "../outside.md"] {
            let path = "ref/chat/task_row.md"
            let harness = try await makeTaskHarness(
                records: [Self.taskRecord(path: path, taskPath: taskPath)]
            )
            XCTAssertTrue(harness.model.perform(.select(id: path)))
            var beeps = 0
            harness.model.beep = { beeps += 1 }
            XCTAssertTrue(harness.model.perform(.open(.task)))
            XCTAssertEqual(beeps, 1)
            XCTAssertTrue(harness.opener.taskOpens.isEmpty)
            XCTAssertTrue(harness.opener.noteOpens.isEmpty)
            XCTAssertEqual(harness.dismissed, 0)
        }
    }

    func testTaskActionsSectionsVaryWithTask() async throws {
        let path = "ref/chat/task_row.md"
        let withTask = try await makeTaskHarness(
            records: [Self.taskRecord(path: path, taskPath: "sase.md")]
        )
        XCTAssertTrue(withTask.model.perform(.select(id: path)))
        XCTAssertEqual(
            try XCTUnwrap(withTask.model.actionsSections().first),
            [.openHighlights, .openNote, .openTask, .reveal]
        )
        let withoutTask = try await makeTaskHarness(
            records: [Self.taskRecord(path: path, taskPath: nil)]
        )
        XCTAssertTrue(withoutTask.model.perform(.select(id: path)))
        XCTAssertEqual(
            try XCTUnwrap(withoutTask.model.actionsSections().first),
            [.openHighlights, .openNote, .reveal]
        )
    }

    func testTaskDeepLinkFallbackChain() {
        let vault = URL(fileURLWithPath: "/vault")
        let url = vault.appendingPathComponent("sase.md")
        XCTAssertEqual(
            WorkspaceRefsOpener.taskDeepLink(for: url, blockID: "ref-attention")?.absoluteString,
            "obsidian://bob-goto-task?path=/vault/sase.md&line=1&block=ref-attention"
        )
        XCTAssertEqual(
            WorkspaceRefsOpener.taskDeepLink(for: url, blockID: nil)?.absoluteString,
            "obsidian://bob-goto-task?path=/vault/sase.md&line=1"
        )
        XCTAssertEqual(
            WorkspaceRefsOpener.taskDeepLink(for: url, blockID: "bad id")?.absoluteString,
            "obsidian://bob-goto-task?path=/vault/sase.md&line=1"
        )
    }

    // MARK: - Headless Highlights task key

    private func makeTaskTabsHarness(
        records: [RefRecord],
        tabsReader: FakeTabsReader? = nil
    ) async throws -> Harness {
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: records)
        let harness = try makeRenameHarness(fetcher: fetcher, tabsReader: tabsReader)
        await harness.waitForSnapshot(ids: Set(records.map(\.path)))
        return harness
    }

    func testHighlightsTaskOpensFocusedPDFTaskWithoutPresenting() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let path = "ref/chat/task_row.md"
        let harness = try await makeTaskTabsHarness(
            records: [Self.taskRecord(path: path, taskPath: "sase.md")],
            tabsReader: reader
        )
        let items = harness.library.items
        XCTAssertEqual(items.count, 1)
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(items, vault: harness.vault, frontmost: true))
        )
        let presentedBefore = harness.model.presentationCount

        let outcome = await harness.model.openFocusedHighlightsTask()

        XCTAssertEqual(outcome, .opened)
        XCTAssertEqual(harness.opener.taskOpens.count, 1)
        XCTAssertEqual(
            harness.opener.taskOpens.first?.url,
            harness.vault.appendingPathComponent("sase.md")
        )
        XCTAssertEqual(harness.opener.taskOpens.first?.blockID, "ref-attention")
        XCTAssertTrue(harness.opener.noteOpens.isEmpty)
        XCTAssertEqual(harness.library.signals.opens.count(path), 0)
        XCTAssertEqual(harness.model.presentationCount, presentedBefore)
    }

    func testHighlightsTaskUnmatchedPDF() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let path = "ref/chat/task_row.md"
        let harness = try await makeTaskTabsHarness(
            records: [Self.taskRecord(path: path, taskPath: "sase.md")],
            tabsReader: reader
        )
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(fileNames: ["ghost.pdf"], frontmost: true))
        )

        let outcome = await harness.model.openFocusedHighlightsTask()

        XCTAssertEqual(
            outcome,
            .fallback(message: "“ghost.pdf” isn't in your Bob library")
        )
        XCTAssertTrue(harness.opener.taskOpens.isEmpty)
    }

    func testHighlightsTaskCollision() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try await makeTaskTabsHarness(
            records: [
                Self.taskRecord(path: "ref/chat/alpha.md", taskPath: "sase.md"),
                Self.taskRecord(path: "ref/chat/beta.md", taskPath: "sase.md"),
            ],
            tabsReader: reader
        )
        // Both rows share the task_record PDF stem, so the focused tab
        // matches two references.
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(fileNames: ["task_row.pdf"], frontmost: true))
        )

        let outcome = await harness.model.openFocusedHighlightsTask()

        XCTAssertEqual(
            outcome,
            .fallback(message: "Two references match “task_row.pdf” — pick one, then ⌃↩")
        )
        XCTAssertTrue(harness.opener.taskOpens.isEmpty)
    }

    func testHighlightsTaskNoDocuments() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try await makeTaskTabsHarness(
            records: [Self.taskRecord(path: "ref/chat/task_row.md", taskPath: "sase.md")],
            tabsReader: reader
        )
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(fileNames: [], frontmost: true))
        )

        let outcome = await harness.model.openFocusedHighlightsTask()

        XCTAssertEqual(outcome, .fallback(message: "Highlights has no open document"))
        XCTAssertTrue(harness.opener.taskOpens.isEmpty)
    }

    func testHighlightsTaskFailedRead() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try await makeTaskTabsHarness(
            records: [Self.taskRecord(path: "ref/chat/task_row.md", taskPath: "sase.md")],
            tabsReader: reader
        )
        reader.setNextResult(.failed("AX timed out"))

        let outcome = await harness.model.openFocusedHighlightsTask()

        XCTAssertEqual(
            outcome,
            .fallback(message: "Couldn't read Highlights — ⌘R retries")
        )
        XCTAssertTrue(harness.opener.taskOpens.isEmpty)
    }

    func testHighlightsTaskTimeoutShowsRetryMessage() async throws {
        let reader = FakeTabsReader(isTrusted: true, readDelayNanoseconds: 400_000_000)
        let harness = try await makeTaskTabsHarness(
            records: [Self.taskRecord(path: "ref/chat/task_row.md", taskPath: "sase.md")],
            tabsReader: reader
        )
        harness.model.highlightsTaskDeadlineNanoseconds = 50_000_000

        let outcome = await harness.model.openFocusedHighlightsTask()

        XCTAssertEqual(
            outcome,
            .fallback(message: "Highlights didn't answer — try ⌃↩ again")
        )
        // The late read lands discarded: nothing opens after it.
        try? await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertTrue(harness.opener.taskOpens.isEmpty)
        XCTAssertEqual(reader.readCount, 1)
    }

    func testHighlightsTaskWithoutReadingTask() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let path = "ref/chat/task_row.md"
        let harness = try await makeTaskTabsHarness(
            records: [Self.taskRecord(path: path, taskPath: nil)],
            tabsReader: reader
        )
        let items = harness.library.items
        XCTAssertEqual(items.count, 1)
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(items, vault: harness.vault, frontmost: true))
        )

        let outcome = await harness.model.openFocusedHighlightsTask()

        XCTAssertEqual(outcome, .fallback(message: "“Task row” has no reading task"))
        XCTAssertTrue(harness.opener.taskOpens.isEmpty)
    }

    func testHighlightsTaskUntrustedReadsNothing() async throws {
        let reader = FakeTabsReader(isTrusted: false)
        let harness = try await makeTaskTabsHarness(
            records: [Self.taskRecord(path: "ref/chat/task_row.md", taskPath: "sase.md")],
            tabsReader: reader
        )

        let outcome = await harness.model.openFocusedHighlightsTask()

        XCTAssertEqual(outcome, .fallback(message: nil))
        XCTAssertEqual(reader.readCount, 0)
        XCTAssertTrue(harness.opener.taskOpens.isEmpty)
    }

    func testHighlightsTaskLibraryNotLoadedReadsNothing() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let fetcher = FakeRefsFetcher()
        fetcher.listError = NSError(domain: "test", code: 1)
        let harness = try makeRenameHarness(fetcher: fetcher, tabsReader: reader)
        XCTAssertNil(harness.library.lastSuccessAt)

        let outcome = await harness.model.openFocusedHighlightsTask()

        XCTAssertEqual(outcome, .fallback(message: nil))
        XCTAssertEqual(reader.readCount, 0)
        XCTAssertTrue(harness.opener.taskOpens.isEmpty)
    }

    func testHighlightsTaskNotRunningStaysSilent() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try await makeTaskTabsHarness(
            records: [Self.taskRecord(path: "ref/chat/task_row.md", taskPath: "sase.md")],
            tabsReader: reader
        )
        reader.setNextResult(.notRunning)

        let outcome = await harness.model.openFocusedHighlightsTask()

        XCTAssertEqual(outcome, .dropped)
        XCTAssertTrue(harness.opener.taskOpens.isEmpty)
    }

    func testHighlightsTaskSecondCallWhileInFlightDrops() async throws {
        let reader = FakeTabsReader(isTrusted: true, readDelayNanoseconds: 300_000_000)
        let path = "ref/chat/task_row.md"
        let harness = try await makeTaskTabsHarness(
            records: [Self.taskRecord(path: path, taskPath: "sase.md")],
            tabsReader: reader
        )
        let items = harness.library.items
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(items, vault: harness.vault, frontmost: true))
        )
        harness.model.highlightsTaskDeadlineNanoseconds = 30_000_000_000

        let first = Task { await harness.model.openFocusedHighlightsTask() }
        try? await Task.sleep(nanoseconds: 100_000_000)
        let second = await harness.model.openFocusedHighlightsTask()

        XCTAssertEqual(second, .dropped)
        let firstResult = await first.value
        XCTAssertEqual(firstResult, .opened)
        XCTAssertEqual(harness.opener.taskOpens.count, 1)
    }

    func testHighlightsTaskPresentationDuringReadDrops() async throws {
        let reader = FakeTabsReader(isTrusted: true, readDelayNanoseconds: 300_000_000)
        let harness = try await makeTaskTabsHarness(
            records: [Self.taskRecord(path: "ref/chat/task_row.md", taskPath: "sase.md")],
            tabsReader: reader
        )
        let items = harness.library.items
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(items, vault: harness.vault, frontmost: true))
        )
        harness.model.highlightsTaskDeadlineNanoseconds = 30_000_000_000

        let first = Task { await harness.model.openFocusedHighlightsTask() }
        try? await Task.sleep(nanoseconds: 100_000_000)
        harness.model.prepareForPresentation()
        let firstResult = await first.value
        XCTAssertEqual(firstResult, .dropped)
        XCTAssertTrue(harness.opener.taskOpens.isEmpty)
    }

    func testHighlightsTaskFallbackShowKeepsTabsAndBannerUntilLibraryRestores() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let kept = "ref/chat/small_reading.md"
        await harness.waitForModel { $0.listing.contains(id: kept) }
        harness.model.setQuery("small_reading")
        let items = Array(harness.library.items.prefix(2))
        XCTAssertEqual(items.count, 2)
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(items, vault: harness.vault, frontmost: true))
        )

        harness.model.prepareForPresentation(source: .highlightsTaskFallback("boom"))

        XCTAssertTrue(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.banner?.kind, .warning)
        XCTAssertEqual(harness.model.banner?.message, "boom")
        XCTAssertEqual(harness.model.banner?.actions, [])
        await harness.waitForModel { $0.tabsState == .loaded }
        XCTAssertEqual(harness.model.banner?.message, "boom")

        harness.model.prepareForPresentation(source: .library)

        XCTAssertFalse(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.query, "small_reading")
        XCTAssertNil(harness.model.banner)
        XCTAssertEqual(harness.model.selectedID, kept)
    }

    func testHighlightsTaskFallbackWithoutMessageShowsTabsNotRunning() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        reader.setNextResult(.notRunning)

        harness.model.prepareForPresentation(source: .highlightsTaskFallback(nil))

        XCTAssertTrue(harness.model.tabsFilter)
        XCTAssertNil(harness.model.banner)
        await harness.waitForModel { $0.tabsState == .notRunning }
        XCTAssertNil(harness.model.banner)
    }

    func testDefaultAppOpenRecords() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        XCTAssertTrue(harness.model.perform(.select(id: "ref/chat/small_reading.md")))

        XCTAssertTrue(harness.model.perform(.open(.defaultApp)))

        XCTAssertEqual(harness.dismissed, 1)
        XCTAssertEqual(harness.opener.defaultAppOpens.count, 1)
        await harness.waitForOpens(id: "ref/chat/small_reading.md", count: 1)
    }

    func testEscChainOrder() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.query = "reading"
        harness.model.queryDidChange()
        XCTAssertTrue(harness.model.perform(.setScope(.chats)))
        harness.model.installForPreviews(
            items: harness.library.items,
            signals: harness.library.signals,
            query: "re",
            scope: .chats,
            selectedID: harness.model.selectedID,
            banner: RefsBanner(kind: .error, message: "boom", actions: [.tryAgain]),
            refreshState: .idle
        )

        XCTAssertTrue(harness.model.perform(.escape))
        XCTAssertNil(harness.model.banner)
        XCTAssertEqual(harness.model.query, "re")

        XCTAssertTrue(harness.model.perform(.escape))
        XCTAssertEqual(harness.dismissed, 1)
        XCTAssertEqual(harness.model.query, "re")
        XCTAssertEqual(harness.model.scope, .chats)
    }

    func testDeleteBackwardOnEmptyRemovesScope() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        XCTAssertTrue(harness.model.perform(.setScope(.chats)))

        XCTAssertTrue(harness.model.perform(.deleteBackwardOnEmpty))
        XCTAssertEqual(harness.model.scope, .all)
        XCTAssertFalse(harness.model.perform(.deleteBackwardOnEmpty))

        harness.model.query = "x"
        XCTAssertTrue(harness.model.perform(.setScope(.chats)))
        XCTAssertFalse(harness.model.perform(.deleteBackwardOnEmpty))
    }

    func testNavigationWrapsAndClamps() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        let ids = harness.model.listing.orderedIDs
        XCTAssertGreaterThan(ids.count, 2)

        XCTAssertTrue(harness.model.perform(.select(id: ids.last!)))
        XCTAssertTrue(harness.model.perform(.move(.next)))
        XCTAssertEqual(harness.model.selectedID, ids.first)
        XCTAssertTrue(harness.model.perform(.move(.previous)))
        XCTAssertEqual(harness.model.selectedID, ids.last)

        XCTAssertTrue(harness.model.perform(.move(.first)))
        XCTAssertEqual(harness.model.selectedID, ids.first)
        XCTAssertTrue(harness.model.perform(.move(.last)))
        XCTAssertEqual(harness.model.selectedID, ids.last)

        harness.model.visibleRowBudget = 3
        XCTAssertTrue(harness.model.perform(.move(.first)))
        XCTAssertTrue(harness.model.perform(.move(.pageDown)))
        XCTAssertEqual(harness.model.selectedID, ids[2])
        XCTAssertTrue(harness.model.perform(.move(.pageDown)))
        XCTAssertEqual(harness.model.selectedID, ids[4])
        XCTAssertTrue(harness.model.perform(.move(.pageDown)))
        XCTAssertEqual(harness.model.selectedID, ids.last)
    }

    func testSectionJumpsWorkInBrowseAndRestInSearch() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        XCTAssertGreaterThan(harness.model.listing.sections.count, 1)

        XCTAssertTrue(harness.model.perform(.move(.first)))
        let first = harness.model.selectedID
        XCTAssertTrue(harness.model.perform(.move(.nextSection)))
        XCTAssertNotEqual(harness.model.selectedID, first)
        let secondSection = try XCTUnwrap(harness.model.listing.sections.dropFirst().first)
        let secondSectionFirst = secondSection.ids.first
        XCTAssertEqual(harness.model.selectedID, secondSectionFirst)

        harness.model.query = "small"
        harness.model.queryDidChange()
        let searchSelected = harness.model.selectedID
        XCTAssertTrue(harness.model.perform(.move(.nextSection)))
        XCTAssertEqual(harness.model.selectedID, searchSelected)
    }

    func testResetOpenHistoryClearsStats() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        XCTAssertTrue(harness.model.perform(.select(id: "ref/chat/small_reading.md")))
        XCTAssertTrue(harness.model.perform(.open(.highlights)))
        await harness.waitForOpens(id: "ref/chat/small_reading.md", count: 1)

        harness.library.resetOpenHistory()
        XCTAssertEqual(harness.library.signals.opens.count("ref/chat/small_reading.md"), 0)
    }

    func testRowContent() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        let id = harness.model.listing.orderedIDs.first!

        let content = harness.model.rowContent(for: id)
        XCTAssertNotNil(content?.item)
        XCTAssertFalse(content?.caption.isEmpty ?? true)
        XCTAssertFalse(content?.whyHere.isEmpty ?? true)
        XCTAssertFalse(content?.isUnavailable ?? true)
        XCTAssertNil(harness.model.rowContent(for: "ref/chat/missing.md"))
    }

    func testRefreshReranks() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.query = "reading"
        harness.model.queryDidChange()

        XCTAssertTrue(harness.model.perform(.refresh))
    }

    func testScanConsumedWhileRunning() async throws {
        let harness = try makeHarness(environment: [
            "FAKE_BOB_DELAY_SECONDS": "2"
        ])
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }

        XCTAssertTrue(harness.model.perform(.scan))
        XCTAssertTrue(harness.model.isScanning)
        XCTAssertTrue(harness.model.perform(.scan))
        XCTAssertTrue(harness.model.isScanning)
        await harness.waitForScan()
        XCTAssertNotNil(harness.model.scanNotice)
    }

    func testHighlightsSaveScanUsesPanelPreparation() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }
        let selected = "ref/chat/small_reading.md"
        XCTAssertTrue(harness.model.perform(.select(id: selected)))

        let busy = RefsScanHold(
            pdf: "lib/busy.pdf",
            note: selected,
            title: "Reading",
            reason: "coordination_timeout",
            message: "busy"
        )
        // A busy hold alone surfaces only the banner; the refreshed note
        // supplies the footer clause, as after a real Highlights save.
        let saved = RefsScanNote(
            action: "update",
            path: "ref/papers/open.md",
            title: "Open",
            sourcePDF: "lib/open.pdf",
            markerWrite: RefsScanMarkerWrite(mode: "coordinated", editorSavedFirst: true)
        )
        let receipt = RefsPDFUpdates(
            response: RefsScanResponse(notes: [saved], held: [busy])
        )
        harness.model.applyPDFUpdateSurface(
            RefsPDFUpdatePresentation.surface(
                for: receipt,
                panelVisible: true,
                notificationsEnabled: true,
                previouslyNotifiedBusyKeys: []
            )
        )
        XCTAssertFalse(harness.model.pdfUpdateFooterClauses.isEmpty)
        XCTAssertNotNil(harness.model.banner)

        harness.model.requestScan(origin: .highlightsSave(pdfs: ["/vault/lib/open.pdf"]))
        XCTAssertTrue(harness.model.isScanning)
        XCTAssertEqual(harness.model.selectedID, selected)
        XCTAssertTrue(harness.model.pdfUpdateFooterClauses.isEmpty)
        XCTAssertNil(harness.model.banner)
        await harness.waitForScan()
    }

    func testVisibleLibraryRefreshRehydratesInspectorInPlaceAndKeepsCopyFrozen() async throws {
        let notePath = "ref/chat/small_reading.md"
        let temporaryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: temporaryRoot,
            withIntermediateDirectories: true
        )
        let showFixture = temporaryRoot.appendingPathComponent("show.json")
        let recordURL = temporaryRoot.appendingPathComponent("commands.log")
        try Data(showFixtureJSON(path: notePath, quote: "old highlight", count: 8).utf8)
            .write(to: showFixture)
        defer { try? FileManager.default.removeItem(at: temporaryRoot) }

        let harness = try makeHarness(environment: [
            "FAKE_BOB_DELAY_SECONDS": "0.3",
            "FAKE_BOB_RECORD_PATH": recordURL.path,
            "FAKE_BOB_REFS_SHOW_FIXTURE": showFixture.path,
        ])
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }
        XCTAssertTrue(harness.model.perform(.select(id: notePath)))
        harness.model.inspectorRequested()
        await harness.waitForModel {
            $0.inspectorContent(for: notePath)?.highlights.first?.quote == "old highlight 0"
        }
        XCTAssertTrue(harness.model.revealMoreInspectorNotes())
        let oldPage = harness.model.inspectorNotesPage(for: notePath)
        XCTAssertEqual(oldPage.visibleCount(total: 8), 8)

        harness.model.openCopyCard()
        let frozenCopyNotes = try XCTUnwrap(harness.model.copyCard?.notes)
        let inspectorGeneration = harness.model.inspectorGeneration
        let snapshotGeneration = harness.library.snapshotRefreshGeneration
        try Data(showFixtureJSON(path: notePath, quote: "new highlight", count: 4).utf8)
            .write(to: showFixture)
        harness.library.refresh(reason: .manual)

        await harness.waitForModel { model in
            harness.library.snapshotRefreshGeneration > snapshotGeneration
                && self.showCount(recordURL, path: notePath) >= 2
        }
        XCTAssertEqual(
            harness.model.inspectorContent(for: notePath)?.highlights.first?.quote,
            "old highlight 0"
        )
        XCTAssertEqual(harness.model.inspectorGeneration, inspectorGeneration)
        XCTAssertEqual(harness.model.copyCard?.notes, frozenCopyNotes)

        await harness.waitForModel {
            $0.inspectorContent(for: notePath)?.highlights.first?.quote == "new highlight 0"
        }
        XCTAssertEqual(harness.model.selectedID, notePath)
        XCTAssertEqual(harness.model.inspectorGeneration, inspectorGeneration)
        let refreshedPage = harness.model.inspectorNotesPage(for: notePath)
        XCTAssertEqual(refreshedPage.visibleCount(total: 4), 4)
        XCTAssertEqual(refreshedPage.hiddenCount(total: 4), 0)
        XCTAssertEqual(harness.model.copyCard?.notes, frozenCopyNotes)
    }

    func testHiddenLibraryRefreshDoesNotHydrateInspector() async throws {
        let temporaryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: temporaryRoot,
            withIntermediateDirectories: true
        )
        let recordURL = temporaryRoot.appendingPathComponent("commands.log")
        defer { try? FileManager.default.removeItem(at: temporaryRoot) }

        let harness = try makeHarness(environment: [
            "FAKE_BOB_RECORD_PATH": recordURL.path,
        ])
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { false }
        let generation = harness.library.snapshotRefreshGeneration
        harness.library.refresh(reason: .manual)
        await harness.waitForModel { _ in harness.library.snapshotRefreshGeneration > generation }
        try? await Task.sleep(nanoseconds: 100_000_000)
        let record = (try? String(contentsOf: recordURL)) ?? ""
        XCTAssertFalse(record.contains("argv=ref show"))
    }

    func testVisibleBrowseSelectsFirstCreated() async throws {
        let markerDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: markerDir,
            withIntermediateDirectories: true
        )
        let harness = try makeHarness(environment: [
            "FAKE_BOB_SCAN_MARKER_DIR": markerDir.path,
            "FAKE_BOB_REFS_LIST_AFTER_SCAN_FIXTURE": "refs-list-after-scan.json",
        ])
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }

        XCTAssertTrue(harness.model.perform(.scan))
        await harness.waitForScan()
        guard let notice = harness.model.scanNotice else {
            XCTFail("expected scan notice")
            return
        }
        XCTAssertEqual(notice.kind, .succeeded)
        XCTAssertFalse(notice.created.isEmpty)
        let firstSection = harness.model.listing.sections.first
        XCTAssertEqual(firstSection?.kind, .justScanned)
        XCTAssertEqual(
            harness.model.selectedID,
            "ref/chat/omni_report.md"
        )
        XCTAssertTrue(
            harness.model.listing.orderedIDs.contains(
                "ref/papers/harness_notes.md"
            ))
    }

    func testScrollInspectorPublishesRepeatedAndAlternatingCommands() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        let snapshot = PanelSnapshot(harness.model)
        var received: [RefsInspectorScrollDirection] = []
        let cancellable = harness.model.inspectorScrolls.sink {
            received.append($0)
        }

        XCTAssertTrue(harness.model.perform(.scrollInspector(.down)))
        XCTAssertTrue(harness.model.perform(.scrollInspector(.down)))
        XCTAssertTrue(harness.model.perform(.scrollInspector(.up)))
        XCTAssertTrue(harness.model.perform(.scrollInspector(.down)))

        XCTAssertEqual(received, [.down, .down, .up, .down])
        snapshot.assertUnchanged(harness.model)
        XCTAssertEqual(harness.dismissed, 0)
        XCTAssertTrue(harness.opener.highlightsOpens.isEmpty)
        _ = cancellable
    }

    func testRevealReturnsFalseWithoutHydratedContent() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let items = Self.twoPreviewItems()
        harness.model.installForPreviews(
            items: items,
            signals: RefsSignals(),
            query: "",
            scope: .all,
            selectedID: items[0].id,
            banner: nil,
            refreshState: .idle,
            inspector: [:]
        )
        XCTAssertFalse(harness.model.revealMoreInspectorNotes())
    }

    func testRevealReturnsFalseWhenNothingHidden() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let items = Self.twoPreviewItems()
        harness.model.installForPreviews(
            items: items,
            signals: RefsSignals(),
            query: "",
            scope: .all,
            selectedID: items[0].id,
            banner: nil,
            refreshState: .idle,
            inspector: [
                items[0].id: RefsInspectorContent(
                    highlights: Self.twoNotes()
                )
            ]
        )
        XCTAssertFalse(harness.model.revealMoreInspectorNotes())
    }

    func testRevealEmitsRangeAndGeneration() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let items = Self.twoPreviewItems()
        harness.model.installForPreviews(
            items: items,
            signals: RefsSignals(),
            query: "",
            scope: .all,
            selectedID: items[0].id,
            banner: nil,
            refreshState: .idle,
            inspector: [
                items[0].id: RefsInspectorContent(
                    highlights: Self.thirteenNotes()
                )
            ]
        )
        var received: [RefsInspectorNotesReveal] = []
        let cancellable = harness.model.inspectorNoteReveals.sink {
            received.append($0)
        }
        XCTAssertTrue(harness.model.revealMoreInspectorNotes())
        XCTAssertEqual(received.count, 1)
        let firstReveal = try XCTUnwrap(received.first)
        XCTAssertEqual(firstReveal.id, items[0].id)
        XCTAssertEqual(firstReveal.generation, 1)
        XCTAssertEqual(firstReveal.range, 5..<10)
        XCTAssertEqual(
            harness.model.inspectorNotesPage(for: items[0].id).visibleCount(total: 13),
            10
        )
        XCTAssertTrue(harness.model.revealMoreInspectorNotes())
        XCTAssertEqual(received.count, 2)
        let secondReveal = try XCTUnwrap(received.dropFirst().first)
        XCTAssertEqual(secondReveal.range, 10..<13)
        XCTAssertEqual(secondReveal.generation, 2)
        XCTAssertFalse(harness.model.revealMoreInspectorNotes())
        _ = cancellable
    }

    func testRevealResetsOnSelectionChangeAndSurvivesPresentation() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let items = Self.twoPreviewItems()
        harness.model.installForPreviews(
            items: items,
            signals: RefsSignals(),
            query: "",
            scope: .all,
            selectedID: items[0].id,
            banner: nil,
            refreshState: .idle,
            inspector: [
                items[0].id: RefsInspectorContent(highlights: Self.eightNotes()),
                items[1].id: RefsInspectorContent(highlights: Self.eightNotes()),
            ]
        )
        XCTAssertTrue(harness.model.revealMoreInspectorNotes())
        XCTAssertEqual(
            harness.model.inspectorNotesPage(for: items[0].id).generation,
            1
        )
        XCTAssertTrue(harness.model.perform(.move(.next)))
        XCTAssertEqual(harness.model.selectedID, items[1].id)
        XCTAssertEqual(
            harness.model.inspectorNotesPage(for: items[1].id).generation,
            0
        )
        XCTAssertEqual(
            harness.model.inspectorNotesPage(for: items[0].id).visibleCount(total: 8),
            5
        )
        XCTAssertTrue(harness.model.perform(.move(.previous)))
        XCTAssertEqual(harness.model.selectedID, items[0].id)
        XCTAssertEqual(
            harness.model.inspectorNotesPage(for: items[0].id).generation,
            0
        )
        XCTAssertTrue(harness.model.revealMoreInspectorNotes())
        harness.model.prepareForPresentation()
        let current = harness.model.selectedID!
        XCTAssertEqual(
            harness.model.inspectorNotesPage(for: current).generation,
            1
        )
    }

    func testNotesPageSizeClampsAndSeedsFreshPages() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.notesPageSize = 0
        XCTAssertEqual(harness.model.notesPageSize, 1)
        harness.model.notesPageSize = 99
        XCTAssertEqual(harness.model.notesPageSize, 20)
        harness.model.notesPageSize = 5
        let items = Self.twoPreviewItems()
        harness.model.installForPreviews(
            items: items,
            signals: RefsSignals(),
            query: "",
            scope: .all,
            selectedID: items[0].id,
            banner: nil,
            refreshState: .idle,
            inspector: [
                items[0].id: RefsInspectorContent(
                    highlights: Self.eightNotes()
                )
            ]
        )
        // installForPreviews keeps the explicitly set page size.
        XCTAssertEqual(
            harness.model.inspectorNotesPage(for: items[0].id).visibleCount(total: 8),
            5
        )
    }

    func testScrollInspectorConsumesWithoutSubscriberOrSelection() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.installForPreviews(
            items: [],
            signals: RefsSignals(),
            query: "keep",
            scope: .papers,
            selectedID: nil,
            banner: RefsBanner(
                kind: .warning,
                message: "stay",
                actions: [.copyDiagnostic]
            ),
            refreshState: .idle
        )
        let snapshot = PanelSnapshot(harness.model)

        XCTAssertNil(harness.model.selectedID)
        XCTAssertTrue(harness.model.perform(.scrollInspector(.down)))
        XCTAssertTrue(harness.model.perform(.scrollInspector(.up)))
        snapshot.assertUnchanged(harness.model)
        XCTAssertEqual(harness.dismissed, 0)
    }

    func testVisibleSelectionMovedKeepsUserSelection() async throws {
        let markerDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: markerDir,
            withIntermediateDirectories: true
        )
        let harness = try makeHarness(environment: [
            "FAKE_BOB_SCAN_MARKER_DIR": markerDir.path,
            "FAKE_BOB_REFS_LIST_AFTER_SCAN_FIXTURE": "refs-list-after-scan.json",
        ])
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }

        XCTAssertTrue(harness.model.perform(.scan))
        XCTAssertTrue(harness.model.perform(.select(id: "ref/papers/small_ready.md")))
        await harness.waitForScan()
        XCTAssertEqual(harness.model.selectedID, "ref/papers/small_ready.md")
    }

    func testVisibleSearchKeepsQueryAndSelection() async throws {
        let markerDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: markerDir,
            withIntermediateDirectories: true
        )
        let harness = try makeHarness(environment: [
            "FAKE_BOB_SCAN_MARKER_DIR": markerDir.path,
            "FAKE_BOB_REFS_LIST_AFTER_SCAN_FIXTURE": "refs-list-after-scan.json",
        ])
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }
        harness.model.query = "reading"
        harness.model.queryDidChange()
        let selectedBefore = harness.model.selectedID

        XCTAssertTrue(harness.model.perform(.scan))
        await harness.waitForScan()
        XCTAssertEqual(harness.model.query, "reading")
        XCTAssertEqual(harness.model.selectedID, selectedBefore)
        guard let notice = harness.model.scanNotice else {
            XCTFail("expected notice")
            return
        }
        let footer = RefsScanPresentation.footerText(notice, searchMode: true)
        XCTAssertTrue(footer.contains(" · esc shows them"))
    }

    func testHiddenNotifierAndPrepareShowsPending() async throws {
        let markerDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: markerDir,
            withIntermediateDirectories: true
        )
        let harness = try makeHarness(environment: [
            "FAKE_BOB_SCAN_MARKER_DIR": markerDir.path,
            "FAKE_BOB_REFS_LIST_AFTER_SCAN_FIXTURE": "refs-list-after-scan.json",
        ])
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { false }
        var notified: [RefsScanOutcome] = []
        harness.model.scanNotifier = { notified.append($0) }

        XCTAssertTrue(harness.model.perform(.scan))
        await harness.waitForScan()
        XCTAssertEqual(notified.count, 1)
        XCTAssertNil(harness.model.banner)
        harness.model.prepareForPresentation(source: .scanResults)
        XCTAssertEqual(
            harness.model.selectedID,
            "ref/chat/omni_report.md"
        )
        XCTAssertEqual(harness.model.listing.sections.first?.kind, .justScanned)
    }

    func testHiddenNothingNewDoesNotNotify() async throws {
        let nothingURL = try harnessFixtureURL("refs-scan-nothing.json").path
        let harness = try makeHarness(environment: [
            "FAKE_BOB_REFS_SCAN_FIXTURE": nothingURL
        ])
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { false }
        var notified = 0
        harness.model.scanNotifier = { _ in notified += 1 }

        XCTAssertTrue(harness.model.perform(.scan))
        await harness.waitForScan()
        XCTAssertEqual(notified, 0)
    }

    func testScanWithDirtyHoldKeepsCleanResultsAndRefreshesLibrary() async throws {
        let markerDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: markerDir,
            withIntermediateDirectories: true
        )
        let scanURL = try harnessFixtureURL("refs-scan-dirty-mixed.json").path
        let harness = try makeHarness(environment: [
            "FAKE_BOB_REFS_SCAN_FIXTURE": scanURL,
            "FAKE_BOB_REFS_LIST_AFTER_SCAN_FIXTURE": "refs-list-after-scan.json",
            "FAKE_BOB_SCAN_MARKER_DIR": markerDir.path,
        ])
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }

        XCTAssertTrue(harness.model.perform(.scan))
        await harness.waitForScan()

        XCTAssertEqual(harness.model.scanNotice?.kind, .succeeded)
        XCTAssertEqual(
            harness.model.scanNotice?.created.map(\.path),
            ["ref/chat/omni_report.md"]
        )
        XCTAssertTrue(harness.model.listing.contains(id: "ref/chat/omni_report.md"))
        XCTAssertNil(harness.model.banner, "a dirty hold is not a scan failure")
    }

    func testAllDirtyScanDoesNotShowFailureBanner() async throws {
        let scanURL = try harnessFixtureURL("refs-scan-dirty-all.json").path
        let harness = try makeHarness(environment: [
            "FAKE_BOB_REFS_SCAN_FIXTURE": scanURL
        ])
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }

        XCTAssertTrue(harness.model.perform(.scan))
        await harness.waitForScan()

        XCTAssertEqual(harness.model.scanNotice?.kind, .succeeded)
        XCTAssertTrue(harness.model.scanNotice?.created.isEmpty == true)
        XCTAssertNil(harness.model.banner, "all-held is still a successful scan")
    }

    func testNoticeClearsOnHideAfterSeen() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }

        XCTAssertTrue(harness.model.perform(.scan))
        await harness.waitForScan()
        XCTAssertNotNil(harness.model.scanNotice)
        harness.model.panelDidHide()
        XCTAssertNil(harness.model.scanNotice)
    }

    func testPDFUpdateSurfaceSetsFooterClausesAndBusyBanner() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }

        let busy = RefsScanHold(
            pdf: "lib/busy.pdf",
            note: "ref/papers/busy.md",
            title: "Deep Work",
            reason: "coordination_timeout",
            message: "busy"
        )
        let saved = RefsScanNote(
            action: "update",
            path: "ref/papers/a.md",
            title: "A",
            sourcePDF: "lib/a.pdf",
            markerWrite: RefsScanMarkerWrite(mode: "coordinated", editorSavedFirst: true)
        )
        let updates = RefsPDFUpdates(
            response: RefsScanResponse(notes: [saved], held: [busy])
        )
        let surface = RefsPDFUpdatePresentation.surface(
            for: updates,
            panelVisible: true,
            notificationsEnabled: true,
            previouslyNotifiedBusyKeys: []
        )
        harness.model.applyPDFUpdateSurface(surface)

        XCTAssertEqual(
            harness.model.pdfUpdateFooterClauses,
            ["1 PDF refreshed in Highlights"]
        )
        XCTAssertEqual(harness.model.banner?.kind, .warning)
        XCTAssertEqual(harness.model.banner?.actions, [.scanAgain])
        XCTAssertTrue(
            harness.model.banner?.message.hasPrefix("Highlights needs you") == true
        )

        harness.model.performBannerAction(.scanAgain)
        XCTAssertTrue(harness.model.isScanning)
        XCTAssertTrue(harness.model.pdfUpdateFooterClauses.isEmpty)
        await harness.waitForScan()
    }

    func testSelectCatalogNoteIfPresentSelectsAListedRow() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        let path = try XCTUnwrap(harness.model.listing.orderedIDs.dropFirst().first)

        harness.model.selectCatalogNoteIfPresent(path)
        XCTAssertEqual(harness.model.selectedID, path)

        harness.model.selectCatalogNoteIfPresent("ref/missing.md")
        XCTAssertEqual(harness.model.selectedID, path)
    }

    func testPartialAndFailedBanners() async throws {
        let partialURL = try harnessFixtureURL("refs-scan-partial.json").path
        let partial = try makeHarness(environment: [
            "FAKE_BOB_REFS_SCAN_FIXTURE": partialURL,
            "FAKE_BOB_REFS_SCAN_EXIT": "1",
        ])
        await partial.waitForSnapshot()
        partial.model.prepareForPresentation()
        partial.model.panelIsVisible = { true }

        XCTAssertTrue(partial.model.perform(.scan))
        await partial.waitForScan()
        XCTAssertEqual(partial.model.banner?.kind, .warning)
        XCTAssertEqual(partial.model.banner?.actions, [.copyDiagnostic])
        XCTAssertTrue(partial.model.banner?.message.contains("couldn't be scanned") ?? false)
        partial.model.performBannerAction(.copyDiagnostic)
        XCTAssertFalse(partial.pasteboard.strings.isEmpty)
        XCTAssertTrue(
            partial.pasteboard.strings.first?.contains("bob ref scan") == true
        )

        let dirtyURL = try harnessFixtureURL("refs-scan-dirty.json").path
        let failed = try makeHarness(environment: [
            "FAKE_BOB_REFS_SCAN_FIXTURE": dirtyURL,
            "FAKE_BOB_REFS_SCAN_EXIT": "1",
        ])
        await failed.waitForSnapshot()
        failed.model.prepareForPresentation()
        failed.model.panelIsVisible = { true }

        XCTAssertTrue(failed.model.perform(.scan))
        await failed.waitForScan()
        XCTAssertEqual(failed.model.banner?.kind, .error)
        XCTAssertEqual(failed.model.banner?.actions, [.scanAgain, .copyDiagnostic])
        XCTAssertTrue(failed.model.banner?.message.contains("couldn't scan") ?? false)
    }

    func testScanAgainStartsScanAndEscDismissesFirst() async throws {
        let dirtyURL = try harnessFixtureURL("refs-scan-dirty.json").path
        let harness = try makeHarness(environment: [
            "FAKE_BOB_REFS_SCAN_FIXTURE": dirtyURL,
            "FAKE_BOB_REFS_SCAN_EXIT": "1",
        ])
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }

        XCTAssertTrue(harness.model.perform(.scan))
        await harness.waitForScan()
        XCTAssertNotNil(harness.model.banner)
        XCTAssertTrue(harness.model.perform(.escape))
        XCTAssertNil(harness.model.banner)
        harness.model.performBannerAction(.scanAgain)
        await harness.waitForScanStart()
        XCTAssertTrue(harness.model.isScanning)
        await harness.waitForScan()
    }

    func testHiddenPartialAndFailedNotify() async throws {
        let partialURL = try harnessFixtureURL("refs-scan-partial.json").path
        let partial = try makeHarness(environment: [
            "FAKE_BOB_REFS_SCAN_FIXTURE": partialURL,
            "FAKE_BOB_REFS_SCAN_EXIT": "1",
        ])
        await partial.waitForSnapshot()
        partial.model.prepareForPresentation()
        partial.model.panelIsVisible = { false }
        var partialNotified = 0
        partial.model.scanNotifier = { _ in partialNotified += 1 }
        XCTAssertTrue(partial.model.perform(.scan))
        await partial.waitForScan()
        XCTAssertEqual(partialNotified, 1)
        partial.model.prepareForPresentation()
        XCTAssertEqual(partial.model.banner?.kind, .warning)

        let dirtyURL = try harnessFixtureURL("refs-scan-dirty.json").path
        let failed = try makeHarness(environment: [
            "FAKE_BOB_REFS_SCAN_FIXTURE": dirtyURL,
            "FAKE_BOB_REFS_SCAN_EXIT": "1",
        ])
        await failed.waitForSnapshot()
        failed.model.prepareForPresentation()
        failed.model.panelIsVisible = { false }
        var failedNotified = 0
        failed.model.scanNotifier = { _ in failedNotified += 1 }
        XCTAssertTrue(failed.model.perform(.scan))
        await failed.waitForScan()
        XCTAssertEqual(failedNotified, 1)
        failed.model.prepareForPresentation()
        XCTAssertEqual(failed.model.banner?.kind, .error)
        XCTAssertEqual(failed.model.banner?.actions, [.scanAgain, .copyDiagnostic])
    }

    @MainActor
    private struct PanelSnapshot {
        let query: String
        let scope: RefScope
        let selectedID: String?
        let listing: RefsListing
        let banner: RefsBanner?

        init(_ model: RefsPanelModel) {
            query = model.query
            scope = model.scope
            selectedID = model.selectedID
            listing = model.listing
            banner = model.banner
        }

        func assertUnchanged(_ model: RefsPanelModel) {
            XCTAssertEqual(model.query, query)
            XCTAssertEqual(model.scope, scope)
            XCTAssertEqual(model.selectedID, selectedID)
            XCTAssertEqual(model.listing, listing)
            XCTAssertEqual(model.banner, banner)
        }
    }

    private static func twoPreviewItems() -> [RefItem] {
        [
            RefItem(
                id: "ref/chat/alpha.md",
                link: "[[ref/chat/alpha]]",
                rawTitle: "Alpha",
                stem: "alpha",
                kind: .chat,
                state: .ready,
                isBlocked: false,
                pdfPath: "lib/chat/alpha.pdf"
            ),
            RefItem(
                id: "ref/chat/beta.md",
                link: "[[ref/chat/beta]]",
                rawTitle: "Beta",
                stem: "beta",
                kind: .chat,
                state: .ready,
                isBlocked: false,
                pdfPath: "lib/chat/beta.pdf"
            ),
        ]
    }

    private static func renameRecord(
        path: String,
        stem: String,
        added: String? = nil,
        sourceMarkdown: String? = nil
    ) -> RefRecord {
        RefRecord(
            path: path,
            link: "[[\(path.replacingOccurrences(of: ".md", with: ""))]]",
            title: "Rename test reference",
            refType: "blogs",
            status: "ready",
            readingState: "queued",
            added: added,
            addedSource: added == nil ? nil : "created",
            sourcePDF: "lib/blogs/\(stem).pdf",
            sourceMarkdown: sourceMarkdown
        )
    }

    private static func codeItem() -> RefItem {
        RefItem(
            id: "ref/chat/example.md",
            link: "[[ref/chat/example]]",
            rawTitle: "Why sase ace Is Slow",
            stem: "example",
            kind: .chat,
            state: .ready,
            isBlocked: false,
            pdfPath: "lib/chat/example.pdf",
            sourceMarkdown: ".bob/ref-sources/chat/example--abc123/source.md"
        )
    }

    private static func codeResponse(path: String = "ref/chat/example.md") throws -> RefsCodeResponse {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot = source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(
            contentsOf: packageRoot.appendingPathComponent("Tests/Fixtures/refs-code.json")
        )
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        if var reference = json["reference"] as? [String: Any] {
            reference["path"] = path
            json["reference"] = reference
        }
        let patched = try JSONSerialization.data(withJSONObject: json)
        return try JSONDecoder().decode(RefsCodeResponse.self, from: patched)
    }

    private static func linksResponse(path: String = "ref/chat/example.md") throws -> RefsLinksResponse {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot = source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(
            contentsOf: packageRoot.appendingPathComponent("Tests/Fixtures/refs-links.json")
        )
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        if var reference = json["reference"] as? [String: Any] {
            reference["path"] = path
            json["reference"] = reference
        }
        let patched = try JSONSerialization.data(withJSONObject: json)
        return try JSONDecoder().decode(RefsLinksResponse.self, from: patched)
    }

    private static func arrivalRecord(
        path: String,
        stem: String,
        added: String? = nil
    ) -> RefRecord {
        RefRecord(
            path: path,
            link: "[[\(path.replacingOccurrences(of: ".md", with: ""))]]",
            title: "Arrival \(stem)",
            refType: "chat",
            status: "ready",
            readingState: "queued",
            added: added,
            addedSource: added == nil ? nil : "created",
            sourcePDF: "lib/chat/\(stem).pdf"
        )
    }

    private func rememberNonDefaultView(_ model: RefsPanelModel, selected: String) {
        model.setQuery("Arrival")
        XCTAssertTrue(model.perform(.setScope(.chats)))
        if model.listOrder != .newest {
            XCTAssertTrue(model.perform(.toggleNewest))
        }
        XCTAssertTrue(model.perform(.select(id: selected)))
    }

    private func settleLibrary(_ harness: Harness, ids: Set<String>) async {
        await harness.waitForSnapshot(ids: ids)
        // `$items` fans out to `libraryDidPublish` on a follow-up Task.
        try? await Task.sleep(nanoseconds: 250_000_000)
    }

    private func publishRecords(
        _ records: [RefRecord],
        fetcher: FakeRefsFetcher,
        harness: Harness
    ) async {
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: records)
        harness.library.refresh(reason: .manual)
        await settleLibrary(harness, ids: Set(records.map(\.path)))
    }

    private static func eightNotes() -> [RefsShowAnnotation] {
        (1...8).map { index in
            RefsShowAnnotation(
                pageLabel: "\(index)",
                kind: "highlight",
                quote: "Quote \(index)",
                comment: "Comment \(index)"
            )
        }
    }

    private static func thirteenNotes() -> [RefsShowAnnotation] {
        (1...13).map { index in
            RefsShowAnnotation(
                pageLabel: "\(index)",
                kind: "highlight",
                quote: "Quote \(index)",
                comment: "Comment \(index)"
            )
        }
    }

    func testHighlightsTabsShowResetsAndLibraryRestoresTheFilter() async throws {
        let reader = FakeTabsReader(isTrusted: false)
        let harness = try makeHarness(tabsReader: reader, isAdHocSigned: true)
        await harness.waitForSnapshot()
        let kept = "ref/chat/small_reading.md"
        await harness.waitForModel { $0.listing.contains(id: kept) }
        harness.model.setQuery("small")
        harness.model.perform(.setScope(.chats))
        harness.model.perform(.toggleNewest)
        XCTAssertEqual(harness.model.listOrder, .newest)
        XCTAssertTrue(harness.model.listing.contains(id: kept))
        XCTAssertTrue(harness.model.perform(.select(id: kept)))
        let initialInspector = harness.model.inspectorGeneration
        harness.model.noteInspectorOffset(
            id: kept, generation: initialInspector, offset: 90)
        harness.model.noteListOffset(200)
        XCTAssertEqual(harness.model.inspectorRestoreOffset(for: kept), 90)

        harness.model.prepareForPresentation(source: .highlightsTabs)

        XCTAssertTrue(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.scope, .all)
        XCTAssertEqual(harness.model.listOrder, .ranked)
        XCTAssertEqual(harness.model.tabsState, .needsPermission(adHoc: true))
        XCTAssertEqual(reader.readCount, 0)

        harness.model.panelRepresenter()
        XCTAssertEqual(harness.represented, 1)

        harness.model.prepareForPresentation(source: .library)

        XCTAssertFalse(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.tabsState, .off)
        XCTAssertEqual(harness.model.query, "small")
        XCTAssertEqual(harness.model.scope, .chats)
        XCTAssertEqual(harness.model.listOrder, .newest)
        XCTAssertEqual(harness.model.selectedID, kept)
        XCTAssertTrue(harness.model.listing.contains(id: kept))
        XCTAssertEqual(harness.model.inspectorRestoreOffset(for: kept), 90)
        XCTAssertEqual(harness.model.listRestoreOffset, 200)

        harness.model.prepareForPresentation(source: .highlightsTabs)
        harness.model.setQuery("gas")
        harness.model.prepareForPresentation(source: .highlightsTabs)
        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.query, "small")
        XCTAssertEqual(harness.model.scope, .chats)

        harness.model.prepareForPresentation(source: .highlightsTabs)
        harness.model.prepareForPresentation(source: .panelSwitch)
        XCTAssertEqual(harness.model.query, "small")
        XCTAssertEqual(harness.model.scope, .chats)
        XCTAssertFalse(harness.model.tabsFilter)

        harness.model.prepareForPresentation(source: .highlightsTabs)
        harness.model.prepareForPresentation(source: .scanResults)
        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.scope, .all)
        XCTAssertFalse(harness.model.tabsFilter)
        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.scope, .all)
    }

    func testHighlightsKeySelectsCurrentTab() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        await harness.waitForGitBackfill()
        let items = Array(harness.library.items.prefix(2))
        guard items.count == 2 else {
            XCTFail("fixture needs two references, got \(items.count)")
            return
        }
        let snapshot = Self.tabsSnapshot(items, vault: harness.vault, frontmost: true)
        reader.setNextResult(.snapshot(snapshot))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel(
            { $0.tabsState == .loaded },
            label: "tabs loaded"
        )
        XCTAssertEqual(harness.model.selectedID, items[0].id)
        XCTAssertEqual(harness.model.tabsListing?.preselectedID, items[0].id)
        XCTAssertEqual(harness.model.tabsListing?.currentID, items[0].id)

        var changedSignals = harness.library.signals
        changedSignals.today = RefsToday(entries: [
            items[0].id: RefsTodayEntry(order: 0, pomodoroName: "refresh-proof")
        ])
        harness.library.installSnapshotForPreviews(
            items: harness.library.items.filter { $0.id != items[0].id },
            signals: changedSignals,
            refreshState: .idle
        )
        await harness.waitForModel(
            { $0.unavailableIDs.contains(items[0].id) },
            label: "first tab unavailable"
        )
        XCTAssertEqual(harness.model.selectedID, items[0].id)
        XCTAssertEqual(harness.model.tabsListing?.preselectedID, items[0].id)
        XCTAssertEqual(harness.model.tabsListing?.currentID, items[0].id)

        let other = items[1]
        harness.model.setQuery(other.stem)
        XCTAssertTrue(harness.model.listing.contains(id: other.id))
        XCTAssertFalse(harness.model.listing.contains(id: items[0].id))
        XCTAssertNil(harness.model.tabsListing?.currentID)
        changedSignals.today = RefsToday(entries: [
            other.id: RefsTodayEntry(order: 0, pomodoroName: "filtered-refresh-proof")
        ])
        harness.library.installSnapshotForPreviews(
            items: harness.library.items.filter { $0.id != other.id },
            signals: changedSignals,
            refreshState: .idle
        )
        await harness.waitForModel(
            { $0.unavailableIDs.contains(other.id) },
            label: "filtered second tab unavailable"
        )
        XCTAssertNil(harness.model.tabsListing?.currentID)
    }

    func testHighlightsTabsShowHydratesSnapshotSelectedRowOnFirstShow()
        async throws
    {
        let reader = FakeTabsReader(isTrusted: true)
        let temporaryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: temporaryRoot,
            withIntermediateDirectories: true
        )
        let showFixture = temporaryRoot.appendingPathComponent("show.json")
        defer { try? FileManager.default.removeItem(at: temporaryRoot) }
        let harness = try makeHarness(
            environment: ["FAKE_BOB_REFS_SHOW_FIXTURE": showFixture.path],
            tabsReader: reader
        )
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        guard items.count == 2 else {
            XCTFail("fixture needs two references, got \(items.count)")
            return
        }
        try Data(
            showFixtureJSON(path: items[0].id, quote: "first show", count: 3).utf8
        ).write(to: showFixture)
        harness.model.panelIsVisible = { true }
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(items, vault: harness.vault, frontmost: true)
            )
        )
        harness.model.prepareForPresentation(source: .highlightsTabs)
        XCTAssertNil(
            harness.model.selectedID,
            "first show has no stale Tabs selection before the read lands"
        )
        await harness.waitForModel(
            { $0.tabsState == .loaded && $0.selectedID == items[0].id },
            label: "tabs loaded with snapshot selection"
        )
        await harness.waitForModel(
            {
                $0.inspectorContent(for: items[0].id)?.highlights.first?.quote
                    == "first show 0"
            },
            label: "snapshot-selected row hydrates"
        )
    }

    func testHighlightsTabsShowHydratesTabSelectedAfterStalePreselection()
        async throws
    {
        let reader = FakeTabsReader(isTrusted: true)
        let temporaryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: temporaryRoot,
            withIntermediateDirectories: true
        )
        let showFixture = temporaryRoot.appendingPathComponent("show.json")
        defer { try? FileManager.default.removeItem(at: temporaryRoot) }
        let harness = try makeHarness(
            environment: ["FAKE_BOB_REFS_SHOW_FIXTURE": showFixture.path],
            tabsReader: reader
        )
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        guard items.count == 2 else {
            XCTFail("fixture needs two references, got \(items.count)")
            return
        }
        try Data(
            showFixtureJSON(path: items[0].id, quote: "stale show", count: 3).utf8
        ).write(to: showFixture)
        harness.model.panelIsVisible = { true }
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(items, vault: harness.vault, frontmost: true)
            )
        )
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel(
            { $0.tabsState == .loaded && $0.selectedID == items[0].id },
            label: "first tabs show loaded"
        )
        harness.model.panelDidHide()
        reader.setReadDelay(200_000_000)
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    [items[1], items[0]],
                    vault: harness.vault,
                    frontmost: true
                )
            )
        )
        try Data(
            showFixtureJSON(path: items[1].id, quote: "fresh show", count: 3).utf8
        ).write(to: showFixture)
        harness.model.prepareForPresentation(source: .highlightsTabs)
        XCTAssertEqual(
            harness.model.selectedID,
            items[0].id,
            "second show synchronously keeps the stale selection"
        )
        await harness.waitForModel(
            { $0.tabsState == .loaded && $0.selectedID == items[1].id },
            label: "snapshot reselects the current tab"
        )
        await harness.waitForModel(
            {
                $0.inspectorContent(for: items[1].id)?.highlights.first?.quote
                    == "fresh show 0"
            },
            label: "reselected row hydrates"
        )
    }

    func testHighlightsKeySelectsCurrentTabAfterGitBackfill() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let gate = BoundedGitGate()
        defer { gate.release() }
        let base = BobRefsFetcher(client: try bobClient(environment: [:]))
        let fetcher = GatedGitFetcher(wrapping: base, gate: gate)
        let harness = try makeHarness(tabsReader: reader, fetcher: fetcher)
        await harness.waitForSnapshot()
        XCTAssertFalse(
            harness.hasPublishedGitBackfill,
            "snapshot must publish before the held git lane"
        )
        let earlyItems = Array(harness.library.items.prefix(2))
        guard earlyItems.count == 2 else {
            XCTFail("fixture needs two references, got \(earlyItems.count)")
            return
        }
        let snapshot = Self.tabsSnapshot(
            earlyItems,
            vault: harness.vault,
            frontmost: true
        )
        reader.setNextResult(.snapshot(snapshot))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel(
            { $0.tabsState == .loaded },
            label: "tabs loaded while git held"
        )
        XCTAssertEqual(harness.model.selectedID, earlyItems[0].id)
        XCTAssertEqual(
            harness.model.tabsListing?.preselectedID,
            earlyItems[0].id
        )
        XCTAssertEqual(harness.model.tabsListing?.currentID, earlyItems[0].id)
        gate.release()
        await harness.waitForGitBackfill()
        XCTAssertTrue(harness.hasPublishedGitBackfill)
        guard case .idle = harness.library.refreshState else {
            XCTFail("expected idle refresh after git release")
            return
        }
        let items = Array(harness.library.items.prefix(2))
        guard items.count == 2 else {
            XCTFail("fixture needs two references, got \(items.count)")
            return
        }
        var changedSignals = harness.library.signals
        changedSignals.today = RefsToday(entries: [
            items[0].id: RefsTodayEntry(order: 0, pomodoroName: "refresh-proof")
        ])
        harness.library.installSnapshotForPreviews(
            items: harness.library.items.filter { $0.id != items[0].id },
            signals: changedSignals,
            refreshState: .idle
        )
        await harness.waitForModel(
            { $0.unavailableIDs.contains(items[0].id) },
            label: "first tab unavailable after git"
        )
        XCTAssertEqual(harness.model.selectedID, items[0].id)
        XCTAssertEqual(harness.model.tabsListing?.preselectedID, items[0].id)
        XCTAssertEqual(harness.model.tabsListing?.currentID, items[0].id)
        let other = items[1]
        harness.model.setQuery(other.stem)
        XCTAssertTrue(harness.model.listing.contains(id: other.id))
        XCTAssertFalse(harness.model.listing.contains(id: items[0].id))
        XCTAssertNil(harness.model.tabsListing?.currentID)
        changedSignals.today = RefsToday(entries: [
            other.id: RefsTodayEntry(order: 0, pomodoroName: "filtered-refresh-proof")
        ])
        harness.library.installSnapshotForPreviews(
            items: harness.library.items.filter { $0.id != other.id },
            signals: changedSignals,
            refreshState: .idle
        )
        await harness.waitForModel(
            { $0.unavailableIDs.contains(other.id) },
            label: "filtered second tab unavailable after git"
        )
        XCTAssertNil(harness.model.tabsListing?.currentID)
    }

    func testHighlightsKeyFocusPublishesAndReveals() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        XCTAssertEqual(items.count, 2)
        let target = items[0]
        let snapshot = Self.tabsSnapshot([target, items[1]], vault: harness.vault, frontmost: true, pageNumber: 7)
        var received: [RefsInspectorFocus] = []
        let cancellable = harness.model.inspectorFocusRequests.sink { received.append($0) }
        reader.setNextResult(.snapshot(snapshot))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        XCTAssertEqual(harness.model.selectedID, target.id)
        XCTAssertTrue(received.isEmpty)
        harness.model.installForPreviews(
            items: harness.library.items,
            signals: harness.library.signals,
            query: harness.model.query,
            scope: harness.model.scope,
            selectedID: target.id,
            banner: nil,
            refreshState: .idle,
            inspector: [target.id: RefsInspectorContent(highlights: Self.thirteenNotes())]
        )
        await harness.waitForModel { _ in !received.isEmpty }
        let focus = try XCTUnwrap(harness.model.inspectorFocus)
        XCTAssertEqual(focus.id, target.id)
        XCTAssertEqual(focus.index, 6)
        XCTAssertEqual(focus.generation, harness.model.inspectorNotesPage(for: target.id).generation)
        XCTAssertEqual(
            harness.model.inspectorNotesPage(for: target.id).visibleCount(total: 13), 10)
        XCTAssertEqual(received, [focus])

        var lateReceived: [RefsInspectorFocus] = []
        let lateCancellable = harness.model.inspectorFocusRequests.sink {
            lateReceived.append($0)
        }
        XCTAssertTrue(lateReceived.isEmpty)

        harness.model.inspectorLoader.installContentForPreviews([
            target.id: RefsInspectorContent(highlights: Self.thirteenNotes())
        ])
        XCTAssertEqual(received, [focus])
        XCTAssertTrue(lateReceived.isEmpty)
        _ = (cancellable, lateCancellable)
    }

    func testHighlightsKeyFocusUsesContentCachedBeforeTheTabsSnapshot() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        XCTAssertEqual(items.count, 2)
        let target = items[0]
        harness.model.installForPreviews(
            items: harness.library.items,
            signals: harness.library.signals,
            query: "",
            scope: .all,
            selectedID: target.id,
            banner: nil,
            refreshState: .idle,
            inspector: [target.id: RefsInspectorContent(highlights: Self.thirteenNotes())]
        )
        var received: [RefsInspectorFocus] = []
        let cancellable = harness.model.inspectorFocusRequests.sink { received.append($0) }

        reader.setNextResult(.snapshot(
            Self.tabsSnapshot([target, items[1]], vault: harness.vault, frontmost: true, pageNumber: 7)
        ))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded && !received.isEmpty }

        let focus = try XCTUnwrap(harness.model.inspectorFocus)
        XCTAssertEqual(received, [focus])
        XCTAssertEqual(focus.id, target.id)
        XCTAssertEqual(focus.index, 6)
        XCTAssertEqual(focus.generation, harness.model.inspectorNotesPage(for: target.id).generation)
        XCTAssertEqual(
            harness.model.inspectorNotesPage(for: target.id).visibleCount(total: 13), 10)
        _ = cancellable
    }

    func testHighlightsKeyFocusNotOutsideSessionUnknownOrNonNumeric() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        let target = items[0]
        harness.model.installForPreviews(
            items: harness.library.items,
            signals: harness.library.signals,
            query: "",
            scope: .all,
            selectedID: target.id,
            banner: nil,
            refreshState: .idle,
            inspector: [target.id: RefsInspectorContent(highlights: Self.thirteenNotes())]
        )
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertNil(harness.model.inspectorFocus)

        let unknownSnapshot = Self.tabsSnapshot([target, items[1]], vault: harness.vault, frontmost: true, pageNumber: nil)
        var unknownWindow = unknownSnapshot.windows
        unknownWindow[0] = HighlightsTabsSnapshot.Window(
            isMain: true, pageCaption: nil, pageNumber: nil,
            tabs: unknownWindow[0].tabs)
        reader.setNextResult(.snapshot(
            HighlightsTabsSnapshot(windows: unknownWindow, highlightsIsFrontmost: true)))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertNil(harness.model.inspectorFocus)

        let nonNumericSnapshot = Self.tabsSnapshot([target, items[1]], vault: harness.vault, frontmost: true, pageNumber: 7)
        reader.setNextResult(.snapshot(nonNumericSnapshot))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        harness.model.installForPreviews(
            items: harness.library.items,
            signals: harness.library.signals,
            query: harness.model.query,
            scope: harness.model.scope,
            selectedID: target.id,
            banner: nil,
            refreshState: .idle,
            inspector: [target.id: RefsInspectorContent(highlights: [
                RefsShowAnnotation(pageLabel: "iv", kind: "highlight", quote: "a"),
            ])]
        )
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertNil(harness.model.inspectorFocus)
    }

    func testHighlightsKeyFocusReselectionRearmsAndCtrlDCancels() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        let target = items[0]
        let other = items[1]
        let snapshot = Self.tabsSnapshot([target, other], vault: harness.vault, frontmost: true, pageNumber: 7)
        var received: [RefsInspectorFocus] = []
        let cancellable = harness.model.inspectorFocusRequests.sink { received.append($0) }
        reader.setNextResult(.snapshot(snapshot))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        XCTAssertTrue(harness.model.perform(.select(id: other.id)))
        XCTAssertNil(harness.model.inspectorFocus)
        XCTAssertTrue(harness.model.perform(.select(id: target.id)))
        harness.model.installForPreviews(
            items: harness.library.items,
            signals: harness.library.signals,
            query: harness.model.query,
            scope: harness.model.scope,
            selectedID: target.id,
            banner: nil,
            refreshState: .idle,
            inspector: [target.id: RefsInspectorContent(highlights: Self.thirteenNotes())]
        )
        await harness.waitForModel { _ in received.count == 1 }
        XCTAssertEqual(harness.model.inspectorFocus?.id, target.id)
        XCTAssertEqual(received.count, 1)

        XCTAssertTrue(harness.model.perform(.select(id: other.id)))
        XCTAssertNil(harness.model.inspectorFocus)
        XCTAssertTrue(harness.model.perform(.select(id: target.id)))
        XCTAssertEqual(received.count, 2)
        XCTAssertEqual(harness.model.inspectorFocus?.id, target.id)

        XCTAssertTrue(harness.model.perform(.select(id: other.id)))
        harness.model.inspectorLoader.reset()
        XCTAssertTrue(harness.model.perform(.select(id: target.id)))
        XCTAssertNil(harness.model.inspectorFocus)
        harness.model.perform(.scrollInspector(.down))
        XCTAssertNil(harness.model.inspectorFocus)
        harness.model.inspectorLoader.installContentForPreviews([
            target.id: RefsInspectorContent(highlights: Self.thirteenNotes())
        ])
        XCTAssertNil(harness.model.inspectorFocus)
        XCTAssertEqual(received.count, 2)
        _ = cancellable
    }

    func testHighlightsTabsShowClearsRememberedQueryAndReselectsPreselection()
        async throws
    {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        XCTAssertEqual(items.count, 2)
        let snapshot = Self.tabsSnapshot(items, vault: harness.vault, frontmost: true)
        reader.setNextResult(.snapshot(snapshot))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        harness.model.setQuery("gas")
        harness.model.perform(.setScope(.papers))
        XCTAssertEqual(harness.model.query, "gas")
        XCTAssertEqual(harness.model.scope, .papers)

        reader.setNextResult(.snapshot(snapshot))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded && $0.query.isEmpty }

        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.scope, .all)
        XCTAssertEqual(harness.model.listOrder, .ranked)
        XCTAssertTrue(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.selectedID, harness.model.tabsListing?.preselectedID)
    }

    func testHighlightsTabsShowClearsInspectorRestoreAndScrollsToTop() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let kept = "ref/chat/small_reading.md"
        harness.model.installForPreviews(
            items: harness.library.items,
            signals: harness.library.signals,
            query: "small",
            scope: .chats,
            selectedID: kept,
            banner: RefsBanner(kind: .error, message: "boom", actions: []),
            refreshState: .idle,
            listOrder: .newest
        )
        let initialInspector = harness.model.inspectorGeneration
        let initialList = harness.model.listResetGeneration
        harness.model.noteInspectorOffset(
            id: kept,
            generation: initialInspector,
            offset: 90
        )
        XCTAssertEqual(harness.model.inspectorRestoreOffset(for: kept), 90)

        harness.model.prepareForPresentation(source: .highlightsTabs)

        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.scope, .all)
        XCTAssertEqual(harness.model.listOrder, .ranked)
        XCTAssertTrue(harness.model.tabsFilter)
        XCTAssertNil(harness.model.inspectorRestoreOffset(for: kept))
        XCTAssertEqual(harness.model.inspectorGeneration, initialInspector + 1)
        XCTAssertEqual(harness.model.listResetGeneration, initialList + 1)
    }

    func testHighlightsCopyShowOpensCopyCardOnFocusedPDF() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        XCTAssertEqual(items.count, 2)
        let target = items[0]
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(items, vault: harness.vault, frontmost: true))
        )
        harness.model.highlightsCopyDeadlineNanoseconds = 30_000_000_000
        harness.model.prepareForPresentation(source: .highlightsCopy(.card))
        XCTAssertTrue(harness.model.isPendingHighlightsCopyArmed)
        XCTAssertTrue(harness.model.tabsFilter)

        await harness.waitForModel {
            $0.copyCard != nil && $0.pendingHighlightsCopy == nil
        }
        XCTAssertEqual(harness.model.copyCard?.item.id, target.id)
        XCTAssertEqual(harness.model.selectedID, target.id)
        XCTAssertNil(harness.model.pendingHighlightsCopy)
    }

    func testHighlightsCopyBuffersWikiThenCopiesAfterTabsLoad() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        let target = items[0]
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(items, vault: harness.vault, frontmost: true))
        )
        harness.model.highlightsCopyDeadlineNanoseconds = 30_000_000_000
        harness.model.copyCompletion = { _ in }
        harness.model.prepareForPresentation(source: .highlightsCopy(.card))
        XCTAssertTrue(harness.model.isPendingHighlightsCopyArmed)
        harness.model.bufferPendingHighlightsCopyKey(
            characters: "w",
            keyCode: 13,
            modifiers: []
        )

        await harness.waitForPasteboard(containing: target.link)
        XCTAssertEqual(harness.pasteboard.strings, [target.link])
        XCTAssertNil(harness.model.copyCard)
        XCTAssertNil(harness.model.pendingHighlightsCopy)
    }

    func testHighlightsCopyEscapeCancelsAndLeavesTabs() async throws {
        let reader = FakeTabsReader(
            isTrusted: true,
            readDelayNanoseconds: 80_000_000
        )
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(items, vault: harness.vault, frontmost: true))
        )
        harness.model.highlightsCopyDeadlineNanoseconds = 30_000_000_000
        harness.model.prepareForPresentation(source: .highlightsCopy(.card))
        XCTAssertTrue(harness.model.isPendingHighlightsCopyArmed)
        harness.model.bufferPendingHighlightsCopyKey(
            characters: "w",
            keyCode: 13,
            modifiers: []
        )

        XCTAssertTrue(harness.model.perform(.escape))
        XCTAssertNil(harness.model.pendingHighlightsCopy)
        XCTAssertNil(harness.model.copyCard)
        XCTAssertTrue(harness.model.tabsFilter)
        XCTAssertEqual(harness.pasteboard.strings, [])

        await harness.waitForModel { $0.tabsState == .loaded }
        XCTAssertNil(harness.model.copyCard)
        XCTAssertNil(harness.model.pendingHighlightsCopy)
        XCTAssertEqual(harness.pasteboard.strings, [])
    }

    func testHighlightsCopyTimeoutShowsFailedSkeleton() async throws {
        let reader = FakeTabsReader(
            isTrusted: true,
            readDelayNanoseconds: 200_000_000
        )
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(items, vault: harness.vault, frontmost: true))
        )
        harness.model.highlightsCopyDeadlineNanoseconds = 30_000_000_000
        harness.model.prepareForPresentation(source: .highlightsCopy(.card))
        XCTAssertTrue(harness.model.isPendingHighlightsCopyArmed)
        harness.model.bufferPendingHighlightsCopyKey(
            characters: "w",
            keyCode: 13,
            modifiers: []
        )
        harness.model.pendingHighlightsCopyTimedOut()

        XCTAssertEqual(
            harness.model.pendingHighlightsCopy,
            .failed(message: "Highlights didn't answer — try ⌘Y again", entry: .card)
        )
        XCTAssertNil(harness.model.copyCard)
        XCTAssertEqual(harness.pasteboard.strings, [])

        await harness.waitForModel { $0.tabsState == .loaded }
        XCTAssertEqual(
            harness.model.pendingHighlightsCopy,
            .failed(message: "Highlights didn't answer — try ⌘Y again", entry: .card)
        )
        XCTAssertNil(harness.model.copyCard)
    }

    func testHighlightsCodeAndLinkTimeoutMessagesNameTheirRetryChords() async throws {
        for (entry, glyph) in [(RefsCopyEntry.code, "⌘B"), (.links, "⌘L")] {
            let reader = FakeTabsReader(isTrusted: true, readDelayNanoseconds: 200_000_000)
            let harness = try makeHarness(tabsReader: reader)
            await harness.waitForSnapshot()
            let items = Array(harness.library.items.prefix(2))
            reader.setNextResult(
                .snapshot(Self.tabsSnapshot(items, vault: harness.vault, frontmost: true))
            )
            harness.model.prepareForPresentation(source: .highlightsCopy(entry))
            harness.model.pendingHighlightsCopyTimedOut()

            XCTAssertEqual(
                harness.model.pendingHighlightsCopy,
                .failed(message: "Highlights didn't answer — try \(glyph) again", entry: entry)
            )
        }
    }

    func testHighlightsCopyUnmatchedShowsLibraryMessage() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(fileNames: ["cv.pdf"], frontmost: true))
        )
        harness.model.highlightsCopyDeadlineNanoseconds = 30_000_000_000
        harness.model.prepareForPresentation(source: .highlightsCopy(.card))

        await harness.waitForModel {
            if case .failed = $0.pendingHighlightsCopy { return true }
            return false
        }
        XCTAssertEqual(
            harness.model.pendingHighlightsCopy,
            .failed(message: "“cv.pdf” isn't in your Bob library", entry: .card)
        )
        XCTAssertNil(harness.model.copyCard)
        XCTAssertTrue(harness.model.tabsFilter)
    }

    func testHighlightsCopyCollisionShowsPickMessage() async throws {
        let list = try Self.collisionListFixture()
        defer { try? FileManager.default.removeItem(at: list) }
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(
            environment: ["FAKE_BOB_REFS_LIST_FIXTURE": list.path],
            tabsReader: reader
        )
        await harness.waitForSnapshot()
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    fileNames: ["harness_engineering.pdf"],
                    frontmost: true
                )
            )
        )
        harness.model.highlightsCopyDeadlineNanoseconds = 30_000_000_000
        harness.model.prepareForPresentation(source: .highlightsCopy(.card))

        await harness.waitForModel {
            if case .failed = $0.pendingHighlightsCopy { return true }
            return false
        }
        XCTAssertEqual(
            harness.model.pendingHighlightsCopy,
            .failed(
                message: "Two references match “harness_engineering.pdf” — pick one, then ⌘Y",
                entry: .card
            )
        )
        XCTAssertNil(harness.model.copyCard)
    }

    func testHighlightsCodeAndLinkCollisionMessagesNameTheirRetryChords() async throws {
        let list = try Self.collisionListFixture()
        defer { try? FileManager.default.removeItem(at: list) }
        for (entry, glyph) in [(RefsCopyEntry.code, "⌘B"), (.links, "⌘L")] {
            let reader = FakeTabsReader(isTrusted: true)
            let harness = try makeHarness(
                environment: ["FAKE_BOB_REFS_LIST_FIXTURE": list.path],
                tabsReader: reader
            )
            await harness.waitForSnapshot()
            reader.setNextResult(
                .snapshot(Self.tabsSnapshot(fileNames: ["harness_engineering.pdf"], frontmost: true))
            )
            harness.model.prepareForPresentation(source: .highlightsCopy(entry))
            await harness.waitForModel {
                if case .failed = $0.pendingHighlightsCopy { return true }
                return false
            }
            XCTAssertEqual(
                harness.model.pendingHighlightsCopy,
                .failed(
                    message: "Two references match “harness_engineering.pdf” — pick one, then \(glyph)",
                    entry: entry
                )
            )
        }
    }

    func testHighlightsCopyNoDocumentsShowsMessage() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(fileNames: [], frontmost: true))
        )
        harness.model.highlightsCopyDeadlineNanoseconds = 30_000_000_000
        harness.model.prepareForPresentation(source: .highlightsCopy(.card))

        await harness.waitForModel {
            if case .failed = $0.pendingHighlightsCopy { return true }
            return false
        }
        XCTAssertEqual(
            harness.model.pendingHighlightsCopy,
            .failed(message: "Highlights has no open document", entry: .card)
        )
        XCTAssertEqual(harness.model.tabsState, .noDocuments)
        XCTAssertNil(harness.model.copyCard)
    }

    func testHighlightsCopyFailedReadShowsRetryMessage() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        reader.setNextResult(.failed("AX timed out"))
        harness.model.highlightsCopyDeadlineNanoseconds = 30_000_000_000
        harness.model.prepareForPresentation(source: .highlightsCopy(.card))

        await harness.waitForModel {
            if case .failed = $0.pendingHighlightsCopy { return true }
            return false
        }
        XCTAssertEqual(
            harness.model.pendingHighlightsCopy,
            .failed(message: "Couldn't read Highlights — ⌘R retries", entry: .card)
        )
        XCTAssertNil(harness.model.copyCard)
    }

    func testHighlightsCopyPermissionShowsTabsExplainer() async throws {
        let reader = FakeTabsReader(isTrusted: false)
        let harness = try makeHarness(tabsReader: reader, isAdHocSigned: true)
        await harness.waitForSnapshot()
        harness.model.highlightsCopyDeadlineNanoseconds = 30_000_000_000
        harness.model.prepareForPresentation(source: .highlightsCopy(.card))

        XCTAssertNil(harness.model.pendingHighlightsCopy)
        XCTAssertEqual(harness.model.tabsState, .needsPermission(adHoc: true))
        XCTAssertTrue(harness.model.tabsFilter)
        XCTAssertNil(harness.model.copyCard)
    }

    func testHighlightsCopyShowStashesAndLibraryRestoresTheFilter() async throws {
        let reader = FakeTabsReader(isTrusted: false)
        let harness = try makeHarness(tabsReader: reader, isAdHocSigned: true)
        await harness.waitForSnapshot()
        let kept = "ref/chat/small_reading.md"
        await harness.waitForModel { $0.listing.contains(id: kept) }
        harness.model.setQuery("reading")
        harness.model.perform(.setScope(.chats))
        harness.model.perform(.toggleNewest)
        XCTAssertTrue(harness.model.perform(.select(id: kept)))

        harness.model.prepareForPresentation(source: .highlightsCopy(.card))

        XCTAssertTrue(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.scope, .all)
        XCTAssertEqual(harness.model.listOrder, .ranked)
        XCTAssertEqual(harness.model.tabsState, .needsPermission(adHoc: true))
        XCTAssertNil(harness.model.pendingHighlightsCopy)

        harness.model.prepareForPresentation(source: .library)

        XCTAssertFalse(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.tabsState, .off)
        XCTAssertEqual(harness.model.query, "reading")
        XCTAssertEqual(harness.model.scope, .chats)
        XCTAssertEqual(harness.model.listOrder, .newest)
        XCTAssertEqual(harness.model.selectedID, kept)
    }

    func testControllerBuffersCopyKeysAndEscapeCancelsPendingCopy() async throws {
        let reader = FakeTabsReader(
            isTrusted: true,
            readDelayNanoseconds: 80_000_000
        )
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(items, vault: harness.vault, frontmost: true))
        )
        harness.model.highlightsCopyDeadlineNanoseconds = 30_000_000_000
        harness.model.copyCompletion = { _ in }
        harness.model.prepareForPresentation(source: .highlightsCopy(.card))
        let controller = RefsPanelController(model: harness.model)
        let wiki = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: "w",
                charactersIgnoringModifiers: "w",
                isARepeat: false,
                keyCode: 13
            ))
        XCTAssertNil(controller.processKeyEvent(wiki))
        XCTAssertTrue(harness.model.isPendingHighlightsCopyArmed)
        XCTAssertEqual(harness.pasteboard.strings, [])

        let escape = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}",
                isARepeat: false,
                keyCode: 53
            ))
        XCTAssertNil(controller.processKeyEvent(escape))
        XCTAssertNil(harness.model.pendingHighlightsCopy)
        XCTAssertTrue(harness.model.tabsFilter)

        await harness.waitForModel { $0.tabsState == .loaded }
        XCTAssertNil(harness.model.copyCard)
        XCTAssertEqual(harness.pasteboard.strings, [])
    }

    func testControllerReplaysBufferedWikiAfterHighlightsCopyResolves()
        async throws
    {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        let target = items[0]
        reader.setNextResult(
            .snapshot(Self.tabsSnapshot(items, vault: harness.vault, frontmost: true))
        )
        harness.model.highlightsCopyDeadlineNanoseconds = 30_000_000_000
        harness.model.copyCompletion = { _ in }
        harness.model.prepareForPresentation(source: .highlightsCopy(.card))
        let controller = RefsPanelController(model: harness.model)
        let wiki = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: "w",
                charactersIgnoringModifiers: "w",
                isARepeat: false,
                keyCode: 13
            ))
        XCTAssertNil(controller.processKeyEvent(wiki))

        await harness.waitForPasteboard(containing: target.link)
        XCTAssertEqual(harness.pasteboard.strings, [target.link])
    }

    func testResetViewRestoresDefaultsAndAlwaysConsumes() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let kept = "ref/chat/small_reading.md"
        harness.model.installForPreviews(
            items: harness.library.items,
            signals: harness.library.signals,
            query: "small",
            scope: .chats,
            selectedID: kept,
            banner: RefsBanner(kind: .error, message: "boom", actions: []),
            refreshState: .idle,
            listOrder: .newest
        )
        let initialGeneration = harness.model.inspectorGeneration
        harness.model.noteInspectorOffset(
            id: kept,
            generation: initialGeneration,
            offset: 90
        )
        XCTAssertEqual(harness.model.inspectorRestoreOffset(for: kept), 90)

        XCTAssertTrue(harness.model.perform(.resetView))
        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.scope, .all)
        XCTAssertEqual(harness.model.listOrder, .ranked)
        XCTAssertFalse(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.selectedID, harness.model.listing.orderedIDs.first)
        XCTAssertNil(harness.model.banner)
        XCTAssertNil(harness.model.inspectorRestoreOffset(for: kept))
        XCTAssertEqual(harness.model.inspectorGeneration, initialGeneration + 1)

        XCTAssertTrue(harness.model.perform(.resetView))
        XCTAssertEqual(harness.model.inspectorGeneration, initialGeneration + 2)
    }

    func testLibraryPresentationRestoresQueryScopeOrderAndSelection() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let kept = "ref/chat/small_reading.md"
        harness.model.setQuery("small")
        XCTAssertTrue(harness.model.perform(.setScope(.chats)))
        XCTAssertTrue(harness.model.perform(.toggleNewest))
        XCTAssertTrue(harness.model.perform(.select(id: kept)))

        harness.model.prepareForPresentation(source: .library)

        XCTAssertEqual(harness.model.query, "small")
        XCTAssertEqual(harness.model.scope, .chats)
        XCTAssertEqual(harness.model.listOrder, .newest)
        XCTAssertEqual(harness.model.selectedID, kept)
        XCTAssertTrue(harness.model.listing.contains(id: kept))
    }

    func testInspectorOffsetRejectsStaleSelectionAndGeneration() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let kept = "ref/chat/small_reading.md"
        await harness.waitForModel { $0.listing.contains(id: kept) }
        XCTAssertTrue(harness.model.perform(.select(id: kept)))
        let generation = harness.model.inspectorGeneration
        harness.model.noteInspectorOffset(id: kept, generation: generation, offset: 80)
        harness.model.noteInspectorOffset(id: "other", generation: generation, offset: 120)
        harness.model.noteInspectorOffset(id: kept, generation: generation - 1, offset: 150)
        XCTAssertEqual(harness.model.inspectorRestoreOffset(for: kept), 80)
    }

    func testTabsToggleKeepsQueryAndScopeAndEscapeKeepsTheView() async throws {
        let reader = FakeTabsReader(isTrusted: false)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        harness.model.setQuery("harness")
        harness.model.perform(.setScope(.papers))

        XCTAssertTrue(harness.model.perform(.toggleTabs))
        XCTAssertTrue(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.query, "harness")
        XCTAssertEqual(harness.model.scope, .papers)

        XCTAssertTrue(harness.model.perform(.escape))
        XCTAssertEqual(harness.model.query, "harness")
        XCTAssertTrue(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.scope, .papers)
        XCTAssertEqual(harness.dismissed, 1)

        harness.model.setQuery("")
        XCTAssertTrue(harness.model.perform(.deleteBackwardOnEmpty))
        XCTAssertFalse(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.scope, .papers)
        XCTAssertTrue(harness.model.perform(.deleteBackwardOnEmpty))
        XCTAssertEqual(harness.model.scope, .all)

        harness.model.perform(.setScope(.papers))
        harness.model.perform(.toggleTabs)
        XCTAssertTrue(harness.model.perform(.deleteBackwardOnEmpty))
        XCTAssertFalse(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.scope, .papers)
        XCTAssertTrue(harness.model.perform(.deleteBackwardOnEmpty))
        XCTAssertEqual(harness.model.scope, .all)
    }

    func testNewestToggleSelectsFirstAndKeepsMembership() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        let rankedIDs = Set(harness.model.listing.orderedIDs)
        XCTAssertFalse(rankedIDs.isEmpty)
        XCTAssertEqual(harness.model.listOrder, .ranked)

        XCTAssertTrue(harness.model.perform(.toggleNewest))
        XCTAssertEqual(harness.model.listOrder, .newest)
        XCTAssertEqual(harness.model.listing.order, .newest)
        XCTAssertEqual(Set(harness.model.listing.orderedIDs), rankedIDs)
        XCTAssertEqual(
            harness.model.selectedID,
            harness.model.listing.orderedIDs.first
        )

        harness.model.setQuery("small")
        let searchIDs = Set(harness.model.listing.orderedIDs)
        XCTAssertFalse(searchIDs.isEmpty)
        XCTAssertTrue(harness.model.perform(.toggleNewest))
        XCTAssertEqual(harness.model.listOrder, .ranked)
        XCTAssertEqual(Set(harness.model.listing.orderedIDs), searchIDs)
        XCTAssertTrue(harness.model.perform(.toggleNewest))
        XCTAssertEqual(harness.model.listOrder, .newest)
        XCTAssertEqual(Set(harness.model.listing.orderedIDs), searchIDs)
        XCTAssertEqual(
            harness.model.selectedID,
            harness.model.listing.orderedIDs.first
        )
    }

    func testNewestAndTabsAreExclusiveAndKeepQueryAndScope() async throws {
        let reader = FakeTabsReader(isTrusted: false)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        harness.model.setQuery("harness")
        harness.model.perform(.setScope(.papers))

        XCTAssertTrue(harness.model.perform(.toggleTabs))
        XCTAssertTrue(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.listOrder, .ranked)

        XCTAssertTrue(harness.model.perform(.toggleNewest))
        XCTAssertFalse(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.listOrder, .newest)
        XCTAssertEqual(harness.model.query, "harness")
        XCTAssertEqual(harness.model.scope, .papers)

        XCTAssertTrue(harness.model.perform(.toggleTabs))
        XCTAssertTrue(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.listOrder, .ranked)
        XCTAssertEqual(harness.model.query, "harness")
        XCTAssertEqual(harness.model.scope, .papers)
    }

    func testNewestEscapeAndBackspaceAndPresentationRestore() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.setQuery("small")
        harness.model.perform(.setScope(.papers))
        XCTAssertTrue(harness.model.perform(.toggleNewest))

        XCTAssertTrue(harness.model.perform(.escape))
        XCTAssertEqual(harness.model.query, "small")
        XCTAssertEqual(harness.model.listOrder, .newest)
        XCTAssertEqual(harness.model.scope, .papers)
        XCTAssertEqual(harness.dismissed, 1)

        harness.model.prepareForPresentation()
        XCTAssertEqual(harness.model.query, "small")
        XCTAssertEqual(harness.model.listOrder, .newest)
        XCTAssertEqual(harness.model.scope, .papers)

        harness.model.setQuery("")
        XCTAssertTrue(harness.model.perform(.deleteBackwardOnEmpty))
        XCTAssertEqual(harness.model.listOrder, .ranked)
        XCTAssertEqual(harness.model.scope, .papers)

        XCTAssertTrue(harness.model.perform(.deleteBackwardOnEmpty))
        XCTAssertEqual(harness.model.scope, .all)

        XCTAssertTrue(harness.model.perform(.toggleNewest))
        harness.model.prepareForPresentation()
        XCTAssertEqual(harness.model.listOrder, .newest)
        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.scope, .all)
    }

    func testRefreshKeepsSelectionInNewest() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        XCTAssertTrue(harness.model.perform(.toggleNewest))
        let kept = "ref/chat/small_reading.md"
        XCTAssertTrue(harness.model.perform(.select(id: kept)))
        let generation = harness.library.snapshotRefreshGeneration

        XCTAssertTrue(harness.model.perform(.refresh))
        await harness.waitForModel { model in
            harness.library.snapshotRefreshGeneration > generation
                && model.selectedID == kept
                && model.listing.order == .newest
        }
        XCTAssertEqual(harness.model.selectedID, kept)
        XCTAssertEqual(harness.model.listing.order, .newest)
    }

    func testVisibleScanSelectsFirstCreatedInNewest() async throws {
        let markerDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: markerDir,
            withIntermediateDirectories: true
        )
        let harness = try makeHarness(environment: [
            "FAKE_BOB_SCAN_MARKER_DIR": markerDir.path,
            "FAKE_BOB_REFS_LIST_AFTER_SCAN_FIXTURE": "refs-list-after-scan.json",
        ])
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }
        XCTAssertTrue(harness.model.perform(.toggleNewest))

        XCTAssertTrue(harness.model.perform(.scan))
        await harness.waitForScan()
        XCTAssertEqual(harness.model.listOrder, .newest)
        XCTAssertEqual(harness.model.listing.order, .newest)
        XCTAssertEqual(
            harness.model.selectedID,
            "ref/chat/omni_report.md"
        )
        XCTAssertTrue(
            harness.model.listing.orderedIDs.contains(
                "ref/papers/harness_notes.md"
            ))
    }

    func testSyntheticTabsSurviveLibraryPublicationAndBlockNoteActions() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let tabName = "outside_library.pdf"
        let snapshot = HighlightsTabsSnapshot(
            windows: [
                HighlightsTabsSnapshot.Window(
                    isMain: true,
                    tabs: [
                        HighlightsTabsSnapshot.Tab(
                            fileName: tabName,
                            isSelected: true
                        )
                    ]
                )
            ],
            highlightsIsFrontmost: false
        )
        harness.model.installTabsForPreviews(
            snapshot: snapshot,
            state: .loaded,
            frontmost: false
        )
        let rowID = "highlights-tab:\(tabName)"
        XCTAssertEqual(harness.model.selectedID, rowID)
        XCTAssertEqual(harness.model.rowContent(for: rowID)?.caption, "Not in your library")

        XCTAssertTrue(harness.model.perform(.open(.note)))
        XCTAssertEqual(
            harness.model.banner?.message,
            "“\(tabName)” isn't in your library."
        )
        XCTAssertTrue(harness.model.perform(.open(.task)))
        XCTAssertEqual(
            harness.model.banner?.message,
            "“\(tabName)” isn't in your library."
        )
        XCTAssertTrue(harness.model.perform(.showCopyCard))
        XCTAssertTrue(harness.model.perform(.showCopyEntry(.code)))
        XCTAssertEqual(
            harness.model.banner?.message,
            "“\(tabName)” isn't in your library."
        )
        XCTAssertTrue(harness.model.perform(.showRenameCard))
        XCTAssertTrue(harness.model.perform(.showTodayLinkCard))
        XCTAssertNil(harness.model.todayLinkCard)
        XCTAssertEqual(
            harness.model.banner?.message,
            "“\(tabName)” isn't in your library."
        )

        harness.library.installSnapshotForPreviews(
            items: harness.library.items,
            signals: harness.library.signals,
            refreshState: .idle
        )
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(harness.model.listing.orderedIDs.contains(rowID))
        XCTAssertFalse(harness.model.unavailableIDs.contains(rowID))
        XCTAssertEqual(harness.model.rowContent(for: rowID)?.isUnavailable, false)
    }

    func testMatchedTabSwitchDoesNotRecordAnOpen() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let item = try XCTUnwrap(harness.library.items.first)
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    [item],
                    vault: harness.vault,
                    frontmost: false
                )))

        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        XCTAssertEqual(harness.model.selectedID, item.id)
        XCTAssertTrue(harness.model.perform(.open(.highlights)))
        await harness.waitForModel { _ in !harness.opener.highlightsOpens.isEmpty }
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(harness.opener.highlightsOpens.count, 1)
        XCTAssertTrue(harness.openLogStore.load().isEmpty)
        XCTAssertEqual(harness.library.signals.opens.count(item.id), 0)
    }

    func testTabSwitchUsesTheSwitcherPreselectionOnceInPersistentTabs() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        XCTAssertEqual(items.count, 2)
        harness.model.prepareForPresentation(source: .library)
        reader.setNextResult(.snapshot(
            Self.tabsSnapshot(items, vault: harness.vault, frontmost: false)
        ))
        XCTAssertTrue(harness.model.perform(.toggleTabs))
        await harness.waitForModel { $0.tabsState == .loaded }
        let switched = try XCTUnwrap(items.last?.id)
        XCTAssertTrue(harness.model.perform(.select(id: switched)))
        XCTAssertTrue(harness.model.perform(.open(.highlights)))
        let fileName = URL(fileURLWithPath: items[1].pdfPath).lastPathComponent
        await harness.waitForModel { $0.tabsSession.recency.lastActive(fileName) != nil }
        XCTAssertEqual(harness.opener.highlightsOpens.count, 1)
        XCTAssertTrue(reader.selectedTargets.isEmpty)
        XCTAssertTrue(harness.openLogStore.load().isEmpty)
        XCTAssertEqual(harness.library.signals.opens.count(switched), 0)

        let nextSnapshot = Self.tabsSnapshot(
            [items[1], items[0]],
            vault: harness.vault,
            frontmost: true
        )
        reader.setNextResult(.snapshot(nextSnapshot))
        harness.model.prepareForPresentation(source: .library)
        await harness.waitForModel { $0.tabsState == .loaded }
        let preselected = try XCTUnwrap(harness.model.tabsListing?.preselectedID)
        XCTAssertEqual(preselected, items[1].id)
        XCTAssertEqual(harness.model.selectedID, preselected)
        XCTAssertTrue(harness.model.tabsFilter)

        let manualSelection = items[0].id
        XCTAssertNotEqual(manualSelection, preselected)
        XCTAssertTrue(harness.model.perform(.select(id: manualSelection)))

        reader.setNextResult(
            .snapshot(Self.tabsSnapshot([items[1], items[0]], vault: harness.vault, frontmost: false))
        )
        harness.model.prepareForPresentation(source: .library)
        await harness.waitForModel { $0.tabsState == .loaded }
        XCTAssertEqual(harness.model.selectedID, manualSelection)
    }

    func testHighlightsSessionSwitchRestoresTheLibraryViewWithTabsOff() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let kept = "ref/chat/small_reading.md"
        let items = Array(harness.library.items.prefix(2))
        XCTAssertEqual(items.count, 2)
        harness.model.setQuery("small")
        XCTAssertTrue(harness.model.perform(.setScope(.chats)))
        XCTAssertTrue(harness.model.perform(.toggleNewest))
        XCTAssertTrue(harness.model.listing.contains(id: kept))
        XCTAssertTrue(harness.model.perform(.select(id: kept)))

        reader.setNextResult(.snapshot(
            Self.tabsSnapshot(items, vault: harness.vault, frontmost: false)
        ))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        let switched = try XCTUnwrap(items.last?.id)
        XCTAssertTrue(harness.model.perform(.select(id: switched)))
        XCTAssertTrue(harness.model.perform(.open(.highlights)))
        let fileName = URL(fileURLWithPath: items[1].pdfPath).lastPathComponent
        await harness.waitForModel { $0.tabsSession.recency.lastActive(fileName) != nil }
        XCTAssertEqual(harness.opener.highlightsOpens.count, 1)
        XCTAssertTrue(harness.openLogStore.load().isEmpty)
        XCTAssertEqual(harness.library.signals.opens.count(switched), 0)

        harness.model.prepareForPresentation(source: .library)
        XCTAssertFalse(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.tabsState, .off)
        XCTAssertEqual(harness.model.query, "small")
        XCTAssertEqual(harness.model.scope, .chats)
        XCTAssertEqual(harness.model.listOrder, .newest)
        XCTAssertEqual(harness.model.selectedID, kept)
        XCTAssertTrue(harness.model.listing.contains(id: kept))
    }

    func testUnmatchedSwitchSelectsTheTabAndShowsClosedBanner() async throws {
        let reader = FakeTabsReader(isTrusted: true, selectResult: .notFound)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let fileName = "external_notes.pdf"
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    fileNames: [fileName],
                    frontmost: false
                )))

        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        XCTAssertTrue(harness.model.perform(.open(.highlights)))
        await harness.waitForModel { $0.banner?.message == "That tab was closed in Highlights." }

        XCTAssertEqual(
            reader.selectedTargets,
            [
                HighlightsTabTarget(
                    fileName: fileName,
                    windowOrdinal: 0
                )
            ])
        XCTAssertEqual(harness.dismissed, 1)
        XCTAssertEqual(harness.represented, 1)
    }

    func testHeldEnterOpensWhenFirstTabSnapshotLands() async throws {
        let reader = FakeTabsReader(isTrusted: true, readDelayNanoseconds: 80_000_000)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let item = try XCTUnwrap(harness.library.items.first)
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    [item],
                    vault: harness.vault,
                    frontmost: false
                )))

        harness.model.prepareForPresentation(source: .highlightsTabs)
        XCTAssertEqual(harness.model.tabsState, .loading)
        XCTAssertTrue(harness.model.listing.orderedIDs.isEmpty)
        XCTAssertTrue(harness.model.perform(.open(.highlights)))
        await harness.waitForModel { _ in !harness.opener.highlightsOpens.isEmpty }

        XCTAssertEqual(harness.opener.highlightsOpens.count, 1)
        XCTAssertTrue(harness.openLogStore.load().isEmpty)
        XCTAssertEqual(harness.library.signals.opens.count(item.id), 0)
    }

    func testHeldEnterIsDroppedAfterQueryEditAndFailedRead() async throws {
        let reader = FakeTabsReader(
            isTrusted: true,
            readDelayNanoseconds: 80_000_000
        )
        reader.setNextResult(.failed("Temporary read failure"))
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()

        harness.model.prepareForPresentation(source: .highlightsTabs)
        XCTAssertTrue(harness.model.perform(.open(.highlights)))
        harness.model.setQuery("cancel")
        await harness.waitForModel {
            if case .failed = $0.tabsState { return true }
            return false
        }

        XCTAssertTrue(harness.opener.highlightsOpens.isEmpty)
        if case .failed(_, let hasStaleRows) = harness.model.tabsState {
            XCTAssertFalse(hasStaleRows)
        } else {
            XCTFail("expected failed tab state")
        }
    }

    func testTabsRefreshTakesAnotherSnapshotAndKeepsSelection() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        guard items.count == 2 else {
            XCTFail("fixture needs two references")
            return
        }
        let first = Self.tabsSnapshot(items, vault: harness.vault, frontmost: false)
        reader.setNextResult(.snapshot(first))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        let keepID = items[1].id
        XCTAssertTrue(harness.model.perform(.select(id: keepID)))

        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    Array(items.reversed()),
                    vault: harness.vault,
                    frontmost: true
                )))
        XCTAssertTrue(harness.model.perform(.refresh))
        await harness.waitForModel {
            $0.tabsSession.lastSnapshot?.highlightsIsFrontmost == true
        }

        XCTAssertEqual(harness.model.selectedID, keepID)
        XCTAssertEqual(reader.readCount, 2)
    }

    func testSupersededTabRefreshDoesNotReplaceNewSnapshot() async throws {
        let reader = FakeTabsReader(
            isTrusted: true,
            readDelayNanoseconds: 200_000_000
        )
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let item = try XCTUnwrap(harness.library.items.first)
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    fileNames: ["older_snapshot.pdf"],
                    frontmost: false
                )))

        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { _ in reader.readCount == 1 }
        reader.setReadDelay(0)
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    fileNames: [URL(fileURLWithPath: item.pdfPath).lastPathComponent],
                    frontmost: true
                )))
        XCTAssertTrue(harness.model.perform(.refresh))
        await harness.waitForModel {
            $0.tabsSession.lastSnapshot?.highlightsIsFrontmost == true
        }
        try? await Task.sleep(nanoseconds: 250_000_000)

        XCTAssertEqual(harness.model.tabsState, .loaded)
        XCTAssertEqual(harness.model.tabsListing?.tabs.keys.sorted(), [item.id])
        XCTAssertTrue(harness.model.tabsSession.lastSnapshot?.highlightsIsFrontmost == true)
        XCTAssertEqual(reader.readCount, 2)
    }

    func testCloseRemovesRowSelectsItsNeighbourAndReopensWithoutRecordingOpen() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(3))
        guard items.count == 3 else {
            XCTFail("fixture needs three references")
            return
        }
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    items,
                    vault: harness.vault,
                    frontmost: false
                )))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }

        let orderedIDs = harness.model.listing.orderedIDs
        let targetID = try XCTUnwrap(orderedIDs.dropFirst().first)
        let neighbour = RefsSelectionPolicy.afterRemoving(
            targetID,
            in: harness.model.listing
        )
        let target = try XCTUnwrap(items.first { $0.id == targetID })
        reader.setNextCloseResults([
            .closed(
                Self.tabsSnapshot(
                    items.filter { $0.id != targetID },
                    vault: harness.vault,
                    frontmost: false
                ))
        ])
        var toasts: [RefsTabCloseToast] = []
        harness.model.panelIsVisible = { true }
        harness.model.tabCloseCompletion = { toasts.append($0) }

        XCTAssertTrue(harness.model.perform(.select(id: targetID)))
        XCTAssertTrue(harness.model.canCloseSelectedTab)
        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        XCTAssertFalse(harness.model.listing.orderedIDs.contains(targetID))
        XCTAssertEqual(harness.model.selectedID, neighbour)
        await harness.waitForModel {
            $0.tabsState == .loaded && reader.closeTargets.count == 1
        }

        XCTAssertEqual(
            reader.closeTargets,
            [
                HighlightsTabTarget(
                    fileName: URL(fileURLWithPath: target.pdfPath).lastPathComponent,
                    windowOrdinal: 0
                )
            ])
        XCTAssertEqual(harness.model.tabsSession.closedTabs.count, 1)
        XCTAssertTrue(harness.openLogStore.load().isEmpty)
        XCTAssertEqual(harness.library.signals.opens.count(targetID), 0)
        XCTAssertEqual(toasts.first?.title, "Closed tab")

        XCTAssertTrue(harness.model.perform(.reopenClosedTab))
        await harness.waitForModel { _ in !harness.opener.highlightsOpens.isEmpty }
        XCTAssertEqual(
            harness.opener.highlightsOpens.map { $0.pdf },
            [
                harness.vault.appendingPathComponent(target.pdfPath)
            ])
        XCTAssertTrue(harness.openLogStore.load().isEmpty)
        XCTAssertEqual(harness.library.signals.opens.count(targetID), 0)
    }

    func testRapidClosesReachReaderOneAtATimeInPressOrder() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        reader.setCloseDelay(30_000_000)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(3))
        guard items.count == 3 else {
            XCTFail("fixture needs three references")
            return
        }
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    items,
                    vault: harness.vault,
                    frontmost: false
                )))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }

        let firstID = try XCTUnwrap(harness.model.listing.orderedIDs.first)
        let secondID = try XCTUnwrap(
            RefsSelectionPolicy.afterRemoving(firstID, in: harness.model.listing)
        )
        let firstItem = try XCTUnwrap(items.first { $0.id == firstID })
        let secondItem = try XCTUnwrap(items.first { $0.id == secondID })
        reader.setNextCloseResults([
            .closed(
                Self.tabsSnapshot(
                    items.filter { $0.id != firstID },
                    vault: harness.vault,
                    frontmost: false
                )),
            .closed(Self.tabsSnapshot([], vault: harness.vault, frontmost: false)),
        ])
        var toasts: [RefsTabCloseToast] = []
        harness.model.tabCloseCompletion = { toasts.append($0) }

        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        XCTAssertEqual(harness.model.selectedID, secondID)
        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        XCTAssertFalse(harness.model.listing.orderedIDs.contains(firstID))
        XCTAssertFalse(harness.model.listing.orderedIDs.contains(secondID))

        await harness.waitForModel { $0.tabsState == .noDocuments }
        XCTAssertEqual(
            reader.closeTargets.map(\.fileName),
            [
                URL(fileURLWithPath: firstItem.pdfPath).lastPathComponent,
                URL(fileURLWithPath: secondItem.pdfPath).lastPathComponent,
            ])
        XCTAssertEqual(reader.maxConcurrentCloses, 1)
        XCTAssertEqual(reader.quitCount, 1)
        XCTAssertEqual(harness.model.tabsSession.closedTabs.count, 2)
        XCTAssertEqual(toasts.map(\.title), ["Closed the last tab"])
        XCTAssertTrue(harness.model.perform(.reopenClosedTab))
        XCTAssertTrue(harness.model.perform(.reopenClosedTab))
        XCTAssertEqual(
            harness.opener.highlightsOpens.map { $0.pdf },
            [
                harness.vault.appendingPathComponent(secondItem.pdfPath),
                harness.vault.appendingPathComponent(firstItem.pdfPath),
            ])
        XCTAssertTrue(harness.openLogStore.load().isEmpty)
        XCTAssertEqual(toasts.last?.title, "Closed the last tab")
    }

    func testCloseWorkerStopsWhenQueueEmptiesAndRestartsOnceForSecondBatch() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(3))
        guard items.count == 3 else {
            XCTFail("fixture needs three references")
            return
        }
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    items,
                    vault: harness.vault,
                    frontmost: false
                )))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }

        let firstID = try XCTUnwrap(harness.model.listing.orderedIDs.first)
        reader.setNextCloseResults([
            .closed(
                Self.tabsSnapshot(
                    items.filter { $0.id != firstID },
                    vault: harness.vault,
                    frontmost: false
                ))
        ])
        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        await harness.waitForModel { $0.isCloseIdleForTests && reader.closeTargets.count == 1 }
        let launchesAfterFirst = harness.model.closeWorkerLaunchCountForTests
        XCTAssertEqual(launchesAfterFirst, 1)
        // An idle queue must not chain empty workers.
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(harness.model.isCloseIdleForTests)
        XCTAssertEqual(harness.model.closeWorkerLaunchCountForTests, launchesAfterFirst)

        let secondID = try XCTUnwrap(harness.model.listing.orderedIDs.first)
        let thirdID = try XCTUnwrap(
            RefsSelectionPolicy.afterRemoving(secondID, in: harness.model.listing)
        )
        let secondItem = try XCTUnwrap(items.first { $0.id == secondID })
        let thirdItem = try XCTUnwrap(items.first { $0.id == thirdID })
        reader.setNextCloseResults([
            .closed(
                Self.tabsSnapshot(
                    items.filter { $0.id != firstID && $0.id != secondID },
                    vault: harness.vault,
                    frontmost: false
                )),
            .closed(Self.tabsSnapshot([], vault: harness.vault, frontmost: false)),
        ])
        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        await harness.waitForModel { $0.isCloseIdleForTests && reader.closeTargets.count == 3 }
        XCTAssertEqual(harness.model.closeWorkerLaunchCountForTests, launchesAfterFirst + 1)
        XCTAssertEqual(
            reader.closeTargets.map(\.fileName),
            [
                URL(fileURLWithPath: items.first { $0.id == firstID }!.pdfPath).lastPathComponent,
                URL(fileURLWithPath: secondItem.pdfPath).lastPathComponent,
                URL(fileURLWithPath: thirdItem.pdfPath).lastPathComponent,
            ])
        XCTAssertEqual(reader.maxConcurrentCloses, 1)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(harness.model.isCloseIdleForTests)
        XCTAssertEqual(harness.model.closeWorkerLaunchCountForTests, launchesAfterFirst + 1)
    }

    func testCloseBlockedWhileRenameWriteRunsThenWorksAfterSettlement() async throws {
        let path = "ref/blogs/rename_guard_test.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "rename_guard_test")]
        )
        fetcher.renameDelayNanoseconds = 300_000_000
        fetcher.renameResponse = RefsRenameResponse(
            schemaVersion: 1,
            ok: true,
            from: RefsRenameLocation(path: path, stem: "rename_guard_test"),
            to: RefsRenameLocation(path: path, stem: "rename_guard_test"),
            links: RefsRenameLinks(rewritten: 0, files: []),
            outcome: "renamed",
            changed: false
        )
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeRenameHarness(fetcher: fetcher, tabsReader: reader)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        let item = try XCTUnwrap(harness.library.items.first)
        harness.model.installTabsForPreviews(
            snapshot: Self.tabsSnapshot([item], vault: harness.vault, frontmost: false),
            state: .loaded,
            frontmost: false
        )
        let rowID = item.id
        XCTAssertTrue(harness.model.canCloseTab(id: rowID))

        harness.model.openRenameCard()
        harness.model.editRenameDraft("rename_guard_test")
        harness.model.handleRenameCardKey(.submit)
        await harness.waitForModel { $0.isRenaming }
        let resetGeneration = harness.model.inspectorGeneration
        harness.model.query = "rename in progress"
        XCTAssertTrue(harness.model.perform(.resetView))
        XCTAssertEqual(harness.model.query, "rename in progress")
        XCTAssertEqual(harness.model.inspectorGeneration, resetGeneration)
        XCTAssertFalse(harness.model.canCloseTab(id: rowID))
        XCTAssertFalse(harness.model.canCloseSelectedTab)

        let selectedBefore = harness.model.selectedID
        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        XCTAssertTrue(harness.model.perform(.closeTab(id: rowID)))
        XCTAssertTrue(reader.closeTargets.isEmpty)
        XCTAssertTrue(harness.model.listing.orderedIDs.contains(rowID))
        XCTAssertEqual(harness.model.selectedID, selectedBefore)

        await harness.waitForModel { !$0.isRenaming }
        XCTAssertTrue(harness.model.canCloseTab(id: rowID))
        reader.setNextCloseResults([
            .closed(
                Self.tabsSnapshot(
                    [],
                    vault: harness.vault,
                    frontmost: false
                ))
        ])
        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        await harness.waitForModel { $0.isCloseIdleForTests && reader.closeTargets.count == 1 }
        XCTAssertFalse(harness.model.listing.orderedIDs.contains(rowID))
    }

    func testCloseBlockedWhileTodayLinkWriteRunsThenWorksAfterSettlement() async throws {
        let path = "ref/blogs/today_link_test.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "today_link_test")]
        )
        let gate = TodayLinkResponseGate()
        fetcher.todayLinkHandler = { _, _, _ in try await gate.respond() }
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeRenameHarness(fetcher: fetcher, tabsReader: reader)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        let item = try XCTUnwrap(harness.library.items.first)
        harness.model.installTabsForPreviews(
            snapshot: Self.tabsSnapshot([item], vault: harness.vault, frontmost: false),
            state: .loaded,
            frontmost: false
        )
        let rowID = item.id
        harness.model.todayLinkPreviewDebounce = {}
        harness.model.openTodayLinkCard()
        await gate.waitForRequests(1)
        await gate.resolve(0, with: .success(try todayLinkFixture("refs-today-listing.json")))
        await harness.waitForModel { $0.todayLinkCard?.phase == .ready }
        harness.model.handleTodayLinkCardKey(.submit)
        await harness.waitForModel { $0.isLinkingToday }
        XCTAssertTrue(harness.model.perform(.showCopyEntry(.links)))
        XCTAssertNil(harness.model.copyCard)
        let resetGeneration = harness.model.inspectorGeneration
        harness.model.query = "link in progress"
        XCTAssertTrue(harness.model.perform(.resetView))
        XCTAssertEqual(harness.model.query, "link in progress")
        XCTAssertEqual(harness.model.inspectorGeneration, resetGeneration)
        XCTAssertFalse(harness.model.canCloseTab(id: rowID))

        let selectedBefore = harness.model.selectedID
        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        XCTAssertTrue(harness.model.perform(.closeTab(id: rowID)))
        XCTAssertTrue(reader.closeTargets.isEmpty)
        XCTAssertTrue(harness.model.listing.orderedIDs.contains(rowID))
        XCTAssertEqual(harness.model.selectedID, selectedBefore)

        await gate.waitForRequests(2)
        await gate.resolve(1, with: .success(try todayLinkFixture("refs-today-linked.json")))
        await harness.waitForModel { !$0.isLinkingToday }
        XCTAssertTrue(harness.model.canCloseTab(id: rowID))
        reader.setNextCloseResults([
            .closed(
                Self.tabsSnapshot(
                    [],
                    vault: harness.vault,
                    frontmost: false
                ))
        ])
        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        await harness.waitForModel { $0.isCloseIdleForTests && reader.closeTargets.count == 1 }
        XCTAssertFalse(harness.model.listing.orderedIDs.contains(rowID))
    }

    func testFailedCloseRestoresAndSelectsRowWithFailureBanner() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let item = try XCTUnwrap(harness.library.items.first)
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    [item],
                    vault: harness.vault,
                    frontmost: false
                )))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        reader.setNextCloseResults([.failed("close failed")])
        harness.model.panelIsVisible = { true }

        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        await harness.waitForModel {
            $0.listing.orderedIDs.contains(item.id)
                && $0.selectedID == item.id
                && $0.banner?.message
                    == RefsTabClosePresentation.failureMessage(title: item.title.text)
                && $0.tabsState != .loading
        }
        XCTAssertTrue(harness.model.perform(.reopenClosedTab))
        XCTAssertTrue(harness.opener.highlightsOpens.isEmpty)
    }

    func testAlreadyClosedRemovesRowAndRefreshesWithoutBanner() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let item = try XCTUnwrap(harness.library.items.first)
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    [item],
                    vault: harness.vault,
                    frontmost: false
                )))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        reader.setNextCloseResults([.notFound])
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    [],
                    vault: harness.vault,
                    frontmost: false
                )))

        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        await harness.waitForModel {
            $0.tabsState == .noDocuments
                && !$0.listing.orderedIDs.contains(item.id)
        }
        XCTAssertNil(harness.model.banner)
        XCTAssertFalse(harness.model.listing.orderedIDs.contains(item.id))
    }

    func testSyntheticTabClosesWithoutNoteWarningAndReopensKnownPath() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let url = URL(fileURLWithPath: "/tmp/outside_library.pdf")
        let snapshot = HighlightsTabsSnapshot(
            windows: [
                HighlightsTabsSnapshot.Window(
                    isMain: true,
                    tabs: [
                        HighlightsTabsSnapshot.Tab(
                            fileName: url.lastPathComponent,
                            documentPath: url.path,
                            isSelected: true
                        )
                    ]
                )
            ],
            highlightsIsFrontmost: false
        )
        harness.model.installTabsForPreviews(
            snapshot: snapshot,
            state: .loaded,
            frontmost: false
        )
        let rowID = "highlights-tab:\(url.lastPathComponent)"
        reader.setNextCloseResults([
            .closed(
                Self.tabsSnapshot(
                    [],
                    vault: harness.vault,
                    frontmost: false
                ))
        ])

        XCTAssertTrue(harness.model.canCloseTab(id: rowID))
        XCTAssertTrue(harness.model.perform(.closeTab(id: rowID)))
        await harness.waitForModel { $0.tabsState == .noDocuments }
        XCTAssertNil(harness.model.banner)

        XCTAssertTrue(harness.model.perform(.reopenClosedTab))
        await harness.waitForModel { _ in !harness.opener.highlightsOpens.isEmpty }
        XCTAssertEqual(harness.opener.highlightsOpens.first?.pdf, url)
        XCTAssertTrue(harness.openLogStore.load().isEmpty)
    }

    func testCloseTabActionsAppearOnlyForMatchedTabsRows() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let item = try XCTUnwrap(harness.library.items.first)
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    [item],
                    vault: harness.vault,
                    frontmost: false
                )))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }

        let firstActions = try XCTUnwrap(harness.model.actionsSections().first)
        XCTAssertEqual(Array(firstActions.prefix(2)), [.openHighlights, .closeTab])
        XCTAssertEqual(RefsAction.closeTab.title, "Close Tab")
        XCTAssertEqual(RefsAction.closeTab.keyEquivalent, "x")
        XCTAssertEqual(RefsAction.closeTab.keyEquivalentModifierMask, .control)

        reader.setNextCloseResults([
            .closed(
                Self.tabsSnapshot(
                    [],
                    vault: harness.vault,
                    frontmost: false
                ))
        ])
        harness.model.performAction(.closeTab)
        await harness.waitForModel { $0.tabsState == .noDocuments }
        XCTAssertEqual(reader.closeTargets.count, 1)

        XCTAssertTrue(harness.model.perform(.setTabsFilter(false)))
        XCTAssertFalse(harness.model.actionsSections().flatMap { $0 }.contains(.closeTab))

        // A stale close is a consumed no-op and never scrolls.
        var scrolls: [RefsInspectorScrollDirection] = []
        let scrollSubscription = harness.model.inspectorScrolls.sink {
            scrolls.append($0)
        }
        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        XCTAssertTrue(scrolls.isEmpty)
        XCTAssertTrue(reader.closeTargets.count == 1)
        withExtendedLifetime(scrollSubscription) {}
    }

    func testCloseSelectsPreviousNeighbourOnLastRowAndClearsOnlyRow() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        guard items.count == 2 else {
            XCTFail("fixture needs two references")
            return
        }
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    items,
                    vault: harness.vault,
                    frontmost: false
                )))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }

        let lastID = try XCTUnwrap(harness.model.listing.orderedIDs.last)
        let previous = RefsSelectionPolicy.afterRemoving(
            lastID,
            in: harness.model.listing
        )
        XCTAssertTrue(harness.model.perform(.select(id: lastID)))
        reader.setNextCloseResults([
            .closed(
                Self.tabsSnapshot(
                    items.filter { $0.id != lastID },
                    vault: harness.vault,
                    frontmost: false
                )),
            .closed(Self.tabsSnapshot([], vault: harness.vault, frontmost: false)),
        ])
        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        XCTAssertEqual(harness.model.selectedID, previous)
        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        await harness.waitForModel { $0.tabsState == .noDocuments }
        XCTAssertTrue(harness.model.listing.orderedIDs.isEmpty)
        XCTAssertNil(harness.model.selectedID)
        XCTAssertEqual(reader.quitCount, 1)
    }

    func testClosedLastHidesPanelAndShowsLastToast() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let item = try XCTUnwrap(harness.library.items.first)
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    [item],
                    vault: harness.vault,
                    frontmost: false
                )))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        reader.setNextCloseResults([
            .closed(Self.tabsSnapshot([], vault: harness.vault, frontmost: false))
        ])
        var toasts: [RefsTabCloseToast] = []
        harness.model.panelIsVisible = { true }
        harness.model.tabCloseCompletion = { toasts.append($0) }

        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        await harness.waitForModel { $0.tabsState == .noDocuments }
        XCTAssertEqual(harness.dismissed, 1)
        XCTAssertEqual(toasts.map(\.title), ["Closed the last tab"])
        XCTAssertEqual(toasts.first?.isLast, true)
        XCTAssertEqual(reader.quitCount, 1)
        XCTAssertTrue(harness.openLogStore.load().isEmpty)
        XCTAssertEqual(harness.library.signals.opens.count(item.id), 0)
    }

    func testNeedsAttentionHidesPanelWithoutBanner() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let item = try XCTUnwrap(harness.library.items.first)
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    [item],
                    vault: harness.vault,
                    frontmost: false
                )))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        reader.setNextCloseResults([.needsAttention])
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    [item],
                    vault: harness.vault,
                    frontmost: true
                )))
        harness.model.panelIsVisible = { true }

        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        await harness.waitForModel { $0.tabsSession.lastSnapshot?.highlightsIsFrontmost == true }
        XCTAssertEqual(harness.dismissed, 1)
        XCTAssertNil(harness.model.banner)
    }

    func testNotTrustedCloseShowsPermissionState() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let item = try XCTUnwrap(harness.library.items.first)
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    [item],
                    vault: harness.vault,
                    frontmost: false
                )))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }
        reader.setNextCloseResults([.notTrusted])

        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        await harness.waitForModel {
            if case .needsPermission = $0.tabsState { return true }
            return false
        }
        XCTAssertTrue(harness.model.listing.orderedIDs.isEmpty)
    }

    func testClosingRowIsNotResurrectedByInFlightRefresh() async throws {
        let reader = FakeTabsReader(
            isTrusted: true,
            readDelayNanoseconds: 80_000_000
        )
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        let items = Array(harness.library.items.prefix(2))
        guard items.count == 2 else {
            XCTFail("fixture needs two references")
            return
        }
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    items,
                    vault: harness.vault,
                    frontmost: false
                )))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded }

        let targetID = try XCTUnwrap(harness.model.listing.orderedIDs.first)
        reader.setNextResult(
            .snapshot(
                Self.tabsSnapshot(
                    items,
                    vault: harness.vault,
                    frontmost: true
                )))
        XCTAssertTrue(harness.model.perform(.refresh))
        reader.setNextCloseResults([
            .closed(
                Self.tabsSnapshot(
                    items.filter { $0.id != targetID },
                    vault: harness.vault,
                    frontmost: false
                ))
        ])
        XCTAssertTrue(harness.model.perform(.closeSelectedTab))
        XCTAssertFalse(harness.model.listing.orderedIDs.contains(targetID))
        try? await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertFalse(harness.model.listing.orderedIDs.contains(targetID))
        await harness.waitForModel {
            $0.tabsState == .loaded && !$0.listing.orderedIDs.contains(targetID)
        }
    }

    func testReopenOnEmptyStackIsANoOp() async throws {
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeHarness(tabsReader: reader)
        await harness.waitForSnapshot()
        XCTAssertTrue(harness.model.perform(.reopenClosedTab))
        XCTAssertTrue(harness.opener.highlightsOpens.isEmpty)
        XCTAssertTrue(harness.openLogStore.load().isEmpty)
    }

    func testInstallTabsForPreviewsCanHideClosingRows() async throws {
        let harness = try makeHarness(tabsReader: FakeTabsReader(isTrusted: true))
        await harness.waitForSnapshot()
        let item = try XCTUnwrap(harness.library.items.first)
        let snapshot = Self.tabsSnapshot(
            [item],
            vault: harness.vault,
            frontmost: false
        )
        harness.model.installTabsForPreviews(
            snapshot: snapshot,
            state: .loaded,
            frontmost: false
        )
        XCTAssertTrue(harness.model.canCloseTab(id: item.id))
        harness.model.installTabsForPreviews(
            snapshot: snapshot,
            state: .loaded,
            frontmost: false,
            closingIDs: [item.id]
        )
        XCTAssertFalse(harness.model.listing.orderedIDs.contains(item.id))
        XCTAssertFalse(harness.model.canCloseTab(id: item.id))
    }

    func testRefreshForOpenPullsOnceAndThrottlesSecondShow() async throws {
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: "ref/chat/alpha.md", stem: "alpha")]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: ["ref/chat/alpha.md"])
        harness.model.prepareForPresentation()
        harness.model.refreshForOpen()
        await harness.waitForModel { _ in fetcher.pullCalls == 1 }
        harness.model.refreshForOpen()
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(fetcher.pullCalls, 1)
    }

    func testRefreshAwaitsPullBeforeManualRefresh() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let harness = try makeHarness(environment: ["FAKE_BOB_RECORD_PATH": recordURL.path])
        await harness.waitForSnapshot()
        // Drain the git-date backfill (`ref list -g`) that follows every fresh
        // snapshot: it would otherwise land in the record after the clear below
        // and read as the manual refresh running before the pull.
        await harness.waitForModel { _ in
            argvCount(recordURL, prefix: "argv=ref list") >= 2
        }
        harness.model.prepareForPresentation()
        try FileManager.default.removeItem(at: recordURL)
        XCTAssertTrue(harness.model.perform(.refresh))
        await harness.waitForModel { _ in argvCount(recordURL, prefix: "argv=vault-sync -q") == 1 }
        await harness.waitForModel { _ in argvCount(recordURL, prefix: "argv=ref list") >= 1 }
        let record = (try? String(contentsOf: recordURL)) ?? ""
        guard let pullRange = record.range(of: "argv=vault-sync -q"),
            let listRange = record.range(of: "argv=ref list")
        else {
            XCTFail("expected both pull and list in the record")
            return
        }
        XCTAssertTrue(pullRange.lowerBound < listRange.lowerBound)
    }

    func testFailedPullStillRefreshesAndLeavesStateAlone() async throws {
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: "ref/chat/alpha.md", stem: "alpha")]
        )
        fetcher.pullError = RefsTestError.boom
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: ["ref/chat/alpha.md"])
        harness.model.prepareForPresentation()
        XCTAssertNil(harness.model.banner)
        let listsBefore = fetcher.listCalls
        XCTAssertTrue(harness.model.perform(.refresh))
        await harness.waitForModel { _ in fetcher.pullCalls >= 1 }
        await harness.waitForModel { _ in fetcher.listCalls > listsBefore }
        await harness.waitForSnapshot(ids: ["ref/chat/alpha.md"])
        guard case .idle = harness.library.refreshState else {
            XCTFail("a failed pull must leave refreshState idle")
            return
        }
        XCTAssertNil(harness.model.banner)
    }

    func testArrivalJoinsOpenListingKeepingSelection() async throws {
        let fetcher = FakeRefsFetcher()
        let first = Self.renameRecord(path: "ref/chat/alpha.md", stem: "alpha")
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first])
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: ["ref/chat/alpha.md"])
        harness.model.prepareForPresentation()
        let selectedBefore = harness.model.selectedID
        XCTAssertEqual(selectedBefore, "ref/chat/alpha.md")
        let before = harness.model.listing.orderedIDs
        XCTAssertEqual(before, ["ref/chat/alpha.md"])

        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [first, Self.renameRecord(path: "ref/chat/beta.md", stem: "beta")]
        )
        harness.library.refresh(reason: .manual)
        await harness.waitForSnapshot(ids: ["ref/chat/alpha.md", "ref/chat/beta.md"])
        await harness.waitForModel { $0.listing.orderedIDs.contains("ref/chat/beta.md") }
        XCTAssertEqual(harness.model.selectedID, "ref/chat/alpha.md")
    }

    func testContentOnlyPublishDoesNotReorder() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        let before = harness.model.listing.orderedIDs
        // A signals-only publish (Today) refreshes row content in place.
        harness.library.refreshToday(reason: .manual)
        try? await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(harness.model.listing.orderedIDs, before)
    }

    func testOpenCopyCardBlocksArrivalRerank() async throws {
        let fetcher = FakeRefsFetcher()
        let first = Self.renameRecord(path: "ref/chat/alpha.md", stem: "alpha")
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first])
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: ["ref/chat/alpha.md"])
        harness.model.prepareForPresentation()
        harness.model.openCopyCard()
        XCTAssertNotNil(harness.model.copyCard)
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [first, Self.renameRecord(path: "ref/chat/beta.md", stem: "beta")]
        )
        harness.library.refresh(reason: .manual)
        await harness.waitForSnapshot(ids: ["ref/chat/alpha.md", "ref/chat/beta.md"])
        try? await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertFalse(harness.model.listing.orderedIDs.contains("ref/chat/beta.md"))
    }

    func testOpenRenameCardBlocksArrivalRerank() async throws {
        let path = "ref/chat/alpha.md"
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1, refs: [Self.renameRecord(path: path, stem: "alpha")])
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.openRenameCard()
        XCTAssertNotNil(harness.model.renameCard)
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [
                Self.renameRecord(path: path, stem: "alpha"),
                Self.renameRecord(path: "ref/chat/beta.md", stem: "beta"),
            ]
        )
        harness.library.refresh(reason: .manual)
        await harness.waitForSnapshot(ids: [path, "ref/chat/beta.md"])
        try? await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertFalse(harness.model.listing.orderedIDs.contains("ref/chat/beta.md"))
    }

    func testTabsFilterBlocksArrivalRerank() async throws {
        let fetcher = FakeRefsFetcher()
        let first = Self.renameRecord(path: "ref/chat/alpha.md", stem: "alpha")
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first])
        let reader = FakeTabsReader(isTrusted: true)
        let harness = try makeRenameHarness(fetcher: fetcher, tabsReader: reader)
        await harness.waitForSnapshot(ids: ["ref/chat/alpha.md"])
        reader.setNextResult(.snapshot(Self.tabsSnapshot(
            harness.library.items, vault: harness.vault, frontmost: false)))
        harness.model.prepareForPresentation(source: .highlightsTabs)
        await harness.waitForModel { $0.tabsState == .loaded || $0.tabsState == .noDocuments }
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [first, Self.renameRecord(path: "ref/chat/beta.md", stem: "beta")]
        )
        harness.library.refresh(reason: .manual)
        await harness.waitForSnapshot(ids: ["ref/chat/alpha.md", "ref/chat/beta.md"])
        try? await Task.sleep(nanoseconds: 500_000_000)
        // Tabs mode never joins arrivals into the open listing.
        XCTAssertFalse(harness.model.listing.orderedIDs.contains("ref/chat/beta.md"))
    }

    func testVanishedSelectionBlocksArrivalRerank() async throws {
        let fetcher = FakeRefsFetcher()
        let alpha = Self.renameRecord(path: "ref/chat/alpha.md", stem: "alpha")
        let beta = Self.renameRecord(path: "ref/chat/beta.md", stem: "beta")
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [alpha, beta])
        let harness = try makeRenameHarness(fetcher: fetcher)
        await harness.waitForSnapshot(ids: ["ref/chat/alpha.md", "ref/chat/beta.md"])
        harness.model.prepareForPresentation()
        XCTAssertTrue(harness.model.perform(.select(id: "ref/chat/alpha.md")))
        // Alpha vanishes while gamma arrives: the vanished selection stays
        // dimmed in the frozen listing instead of re-ranking.
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [beta, Self.renameRecord(path: "ref/chat/gamma.md", stem: "gamma")]
        )
        harness.library.refresh(reason: .manual)
        await harness.waitForSnapshot(ids: ["ref/chat/beta.md", "ref/chat/gamma.md"])
        await harness.waitForModel { $0.unavailableIDs.contains("ref/chat/alpha.md") }
        XCTAssertTrue(harness.model.listing.orderedIDs.contains("ref/chat/alpha.md"))
        XCTAssertFalse(harness.model.listing.orderedIDs.contains("ref/chat/gamma.md"))
    }

    func testHiddenArrivalResetsViewAndSelectsNewReference() async throws {
        let fetcher = FakeRefsFetcher()
        let first = Self.arrivalRecord(path: "ref/chat/alpha.md", stem: "alpha")
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first])
        let harness = try makeRenameHarness(fetcher: fetcher)
        await settleLibrary(harness, ids: ["ref/chat/alpha.md"])
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { false }
        rememberNonDefaultView(harness.model, selected: "ref/chat/alpha.md")
        let generation = harness.model.inspectorGeneration

        let arrived = Self.arrivalRecord(
            path: "ref/chat/beta.md",
            stem: "beta",
            added: todayDateString()
        )
        await publishRecords([first, arrived], fetcher: fetcher, harness: harness)

        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.scope, .all)
        XCTAssertEqual(harness.model.listOrder, .ranked)
        XCTAssertEqual(harness.model.selectedID, "ref/chat/beta.md")
        XCTAssertEqual(harness.model.inspectorGeneration, generation + 1)

        rememberNonDefaultView(harness.model, selected: "ref/chat/beta.md")
        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.query, "Arrival")
        XCTAssertEqual(harness.model.scope, .chats)
        XCTAssertEqual(harness.model.listOrder, .newest)
    }

    func testPanelSwitchRestoresRememberedView() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        let kept = "ref/chat/small_reading.md"
        harness.model.setQuery("small")
        XCTAssertTrue(harness.model.perform(.setScope(.chats)))
        XCTAssertTrue(harness.model.perform(.toggleNewest))
        XCTAssertTrue(harness.model.perform(.select(id: kept)))
        let generation = harness.model.inspectorGeneration
        harness.model.noteInspectorOffset(id: kept, generation: generation, offset: 90)
        harness.model.panelDidHide()

        harness.model.prepareForPresentation(source: .panelSwitch)

        XCTAssertEqual(harness.model.query, "small")
        XCTAssertEqual(harness.model.scope, .chats)
        XCTAssertEqual(harness.model.listOrder, .newest)
        XCTAssertEqual(harness.model.selectedID, kept)
        XCTAssertEqual(harness.model.inspectorRestoreOffset(for: kept), 90)
    }

    func testPanelSwitchNeverResetsForQualifyingArrival() async throws {
        let fetcher = FakeRefsFetcher()
        let first = Self.arrivalRecord(path: "ref/chat/alpha.md", stem: "alpha")
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first])
        let harness = try makeRenameHarness(fetcher: fetcher)
        await settleLibrary(harness, ids: ["ref/chat/alpha.md"])
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { false }
        rememberNonDefaultView(harness.model, selected: "ref/chat/alpha.md")
        harness.model.panelDidHide()

        let arrived = Self.arrivalRecord(
            path: "ref/chat/beta.md",
            stem: "beta",
            added: todayDateString()
        )
        await publishRecords([first, arrived], fetcher: fetcher, harness: harness)

        harness.model.prepareForPresentation(source: .panelSwitch)
        XCTAssertEqual(harness.model.query, "Arrival")
        XCTAssertEqual(harness.model.scope, .chats)
        XCTAssertEqual(harness.model.listOrder, .newest)
        XCTAssertEqual(harness.model.selectedID, "ref/chat/alpha.md")
        XCTAssertTrue(harness.model.listing.contains(id: "ref/chat/beta.md"))

        // Pending was cleared, so a later ordinary show still restores.
        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.query, "Arrival")
        XCTAssertEqual(harness.model.scope, .chats)
        XCTAssertEqual(harness.model.selectedID, "ref/chat/alpha.md")
    }

    func testPanelSwitchKeyFiresSwitcherAfterMainQueueDrains() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        let controller = RefsPanelController(model: harness.model)
        var fires = 0
        controller.panelSwitcher = { fires += 1 }
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: .control,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: "\t",
                charactersIgnoringModifiers: "\t",
                isARepeat: false,
                keyCode: 48
            )
        )

        XCTAssertNil(controller.processKeyEvent(event))
        XCTAssertEqual(fires, 0)

        let deadline = Date().addingTimeInterval(2)
        while fires == 0, Date() < deadline {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(fires, 1)
    }

    func testPanelSwitchRepeatNeverFiresSwitcher() async throws {
        let harness = try makeHarness()
        await harness.waitForSnapshot()
        harness.model.prepareForPresentation()
        let controller = RefsPanelController(model: harness.model)
        var fires = 0
        controller.panelSwitcher = { fires += 1 }
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: .control,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: "\t",
                charactersIgnoringModifiers: "\t",
                isARepeat: true,
                keyCode: 48
            )
        )

        XCTAssertNil(controller.processKeyEvent(event))
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(fires, 0)
    }

    func testOldOrNilAddedArrivalRestoresRememberedView() async throws {
        let fetcher = FakeRefsFetcher()
        let first = Self.arrivalRecord(path: "ref/chat/alpha.md", stem: "alpha")
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first])
        let harness = try makeRenameHarness(fetcher: fetcher)
        await settleLibrary(harness, ids: ["ref/chat/alpha.md"])
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { false }
        rememberNonDefaultView(harness.model, selected: "ref/chat/alpha.md")

        let renamed = Self.arrivalRecord(
            path: "ref/chat/moved.md",
            stem: "moved",
            added: daysAgoDateString(30)
        )
        await publishRecords([first, renamed], fetcher: fetcher, harness: harness)
        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.query, "Arrival")
        XCTAssertEqual(harness.model.scope, .chats)
        XCTAssertEqual(harness.model.selectedID, "ref/chat/alpha.md")

        let undated = Self.arrivalRecord(path: "ref/chat/undated.md", stem: "undated")
        await publishRecords([first, renamed, undated], fetcher: fetcher, harness: harness)
        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.query, "Arrival")
        XCTAssertEqual(harness.model.scope, .chats)
        XCTAssertEqual(harness.model.selectedID, "ref/chat/alpha.md")
    }

    func testHighlightsTabsShowDefersArrivalResetToNextLibraryShow() async throws {
        let fetcher = FakeRefsFetcher()
        let first = Self.arrivalRecord(path: "ref/chat/alpha.md", stem: "alpha")
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first])
        let reader = FakeTabsReader(isTrusted: false)
        let harness = try makeRenameHarness(fetcher: fetcher, tabsReader: reader)
        await settleLibrary(harness, ids: ["ref/chat/alpha.md"])
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { false }
        rememberNonDefaultView(harness.model, selected: "ref/chat/alpha.md")
        let arrived = Self.arrivalRecord(
            path: "ref/chat/beta.md",
            stem: "beta",
            added: todayDateString()
        )
        await publishRecords([first, arrived], fetcher: fetcher, harness: harness)

        harness.model.prepareForPresentation(source: .highlightsTabs)
        XCTAssertTrue(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.scope, .all)

        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.scope, .all)
        XCTAssertFalse(harness.model.tabsFilter)
        XCTAssertEqual(harness.model.selectedID, "ref/chat/beta.md")
    }

    func testLaterHiddenBatchIsSelectedOnShow() async throws {
        let fetcher = FakeRefsFetcher()
        let first = Self.arrivalRecord(path: "ref/chat/alpha.md", stem: "alpha")
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first])
        let harness = try makeRenameHarness(fetcher: fetcher)
        await settleLibrary(harness, ids: ["ref/chat/alpha.md"])
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { false }
        rememberNonDefaultView(harness.model, selected: "ref/chat/alpha.md")

        let beta = Self.arrivalRecord(
            path: "ref/chat/beta.md",
            stem: "beta",
            added: todayDateString()
        )
        await publishRecords([first, beta], fetcher: fetcher, harness: harness)
        let gamma = Self.arrivalRecord(
            path: "ref/chat/gamma.md",
            stem: "gamma",
            added: todayDateString()
        )
        await publishRecords([first, beta, gamma], fetcher: fetcher, harness: harness)

        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.selectedID, "ref/chat/gamma.md")
    }

    func testSuccessfulRenameDoesNotResetOnNextShow() async throws {
        let oldPath = "ref/chat/old_stem.md"
        let newPath = "ref/chat/new_stem.md"
        let added = todayDateString()
        let fetcher = FakeRefsFetcher()
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.arrivalRecord(path: oldPath, stem: "old_stem", added: added)]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await settleLibrary(harness, ids: [oldPath])
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }
        fetcher.renameResponse = RefsRenameResponse(
            schemaVersion: 1,
            ok: true,
            from: RefsRenameLocation(path: oldPath, stem: "old_stem"),
            to: RefsRenameLocation(path: newPath, stem: "new_stem"),
            links: RefsRenameLinks(rewritten: 0, files: []),
            outcome: "renamed",
            changed: true
        )
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.arrivalRecord(path: newPath, stem: "new_stem", added: added)]
        )
        harness.model.openRenameCard()
        harness.model.editRenameDraft("new_stem")
        harness.model.handleRenameCardKey(.submit)
        await harness.waitForModel { $0.renameCard == nil && $0.selectedID == newPath }

        rememberNonDefaultView(harness.model, selected: newPath)
        harness.model.panelDidHide()
        harness.model.panelIsVisible = { false }
        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.query, "Arrival")
        XCTAssertEqual(harness.model.scope, .chats)
        XCTAssertEqual(harness.model.selectedID, newPath)
    }

    func testSelectingAVisibleArrivalCancelsTheNextShowReset() async throws {
        let fetcher = FakeRefsFetcher()
        let first = Self.arrivalRecord(path: "ref/chat/alpha.md", stem: "alpha")
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first])
        let harness = try makeRenameHarness(fetcher: fetcher)
        await settleLibrary(harness, ids: ["ref/chat/alpha.md"])
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { true }
        XCTAssertTrue(harness.model.perform(.move(.first)))

        let arrived = Self.arrivalRecord(
            path: "ref/chat/beta.md",
            stem: "beta",
            added: todayDateString()
        )
        await publishRecords([first, arrived], fetcher: fetcher, harness: harness)
        await harness.waitForModel { $0.listing.orderedIDs.contains("ref/chat/beta.md") }
        XCTAssertEqual(harness.model.selectedID, "ref/chat/alpha.md")
        XCTAssertEqual(harness.model.query, "")

        XCTAssertTrue(harness.model.perform(.select(id: "ref/chat/beta.md")))
        harness.model.panelDidHide()
        harness.model.panelIsVisible = { false }
        rememberNonDefaultView(harness.model, selected: "ref/chat/beta.md")
        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.query, "Arrival")
        XCTAssertEqual(harness.model.scope, .chats)
        XCTAssertEqual(harness.model.selectedID, "ref/chat/beta.md")
    }

    func testUntouchedVisibleArrivalInsideGraceResetsAndSelectsIt() async throws {
        let fetcher = FakeRefsFetcher()
        let first = Self.arrivalRecord(path: "ref/chat/alpha.md", stem: "alpha")
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first])
        let harness = try makeRenameHarness(fetcher: fetcher)
        await settleLibrary(harness, ids: ["ref/chat/alpha.md"])
        harness.model.prepareForPresentation(source: .library)
        harness.model.panelIsVisible = { true }
        let generation = harness.model.inspectorGeneration

        let arrived = Self.arrivalRecord(
            path: "ref/chat/beta.md",
            stem: "beta",
            added: todayDateString()
        )
        await publishRecords([first, arrived], fetcher: fetcher, harness: harness)
        await harness.waitForModel { $0.selectedID == "ref/chat/beta.md" }
        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.scope, .all)
        XCTAssertEqual(harness.model.inspectorGeneration, generation + 1)
    }

    func testVisibleArrivalBatchSelectsItsFirstListedReference() async throws {
        let clock = TestClock()
        let fetcher = FakeRefsFetcher()
        let first = Self.arrivalRecord(path: "ref/chat/alpha.md", stem: "alpha")
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first])
        let harness = try makeRenameHarness(fetcher: fetcher, now: { clock.now })
        await settleLibrary(harness, ids: [first.path])
        harness.model.prepareForPresentation(source: .library)
        harness.model.panelIsVisible = { true }
        let generation = harness.model.inspectorGeneration

        let added = todayDateString()
        let beta = Self.arrivalRecord(path: "ref/chat/beta.md", stem: "beta", added: added)
        let gamma = Self.arrivalRecord(path: "ref/chat/gamma.md", stem: "gamma", added: added)
        await publishRecords([first, beta, gamma], fetcher: fetcher, harness: harness)

        XCTAssertEqual(harness.model.inspectorGeneration, generation + 1)
        XCTAssertEqual(harness.model.listing.orderedIDs.first, beta.path)
        XCTAssertEqual(harness.model.selectedID, beta.path)
    }

    func testVisibleShowKeepsLatestArrivalBatchWhenResetSelectsItsFirstRow() async throws {
        let fetcher = FakeRefsFetcher()
        let first = Self.arrivalRecord(path: "ref/chat/zeta.md", stem: "zeta")
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first])
        let harness = try makeRenameHarness(fetcher: fetcher)
        await settleLibrary(harness, ids: [first.path])
        harness.model.panelIsVisible = { false }
        rememberNonDefaultView(harness.model, selected: first.path)

        let added = todayDateString()
        let earlier = Self.arrivalRecord(path: "ref/chat/beta.md", stem: "beta", added: added)
        let latest = Self.arrivalRecord(path: "ref/chat/alpha.md", stem: "alpha", added: added)
        await publishRecords([first, earlier], fetcher: fetcher, harness: harness)
        await publishRecords([first, earlier, latest], fetcher: fetcher, harness: harness)
        let generation = harness.model.inspectorGeneration

        harness.model.panelIsVisible = { true }
        harness.model.prepareForPresentation(source: .library)

        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.scope, .all)
        XCTAssertEqual(harness.model.listOrder, .ranked)
        XCTAssertEqual(harness.model.inspectorGeneration, generation + 1)
        XCTAssertEqual(harness.model.listing.orderedIDs.first, latest.path)
        XCTAssertEqual(harness.model.selectedID, latest.path)
    }

    func testTouchedOrExpiredGraceJoinsAndResetsOnTheNextShow() async throws {
        let fetcher = FakeRefsFetcher()
        let first = Self.arrivalRecord(path: "ref/chat/alpha.md", stem: "alpha")
        let arrived = Self.arrivalRecord(
            path: "ref/chat/beta.md",
            stem: "beta",
            added: todayDateString()
        )
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first])
        let harness = try makeRenameHarness(fetcher: fetcher)
        await settleLibrary(harness, ids: ["ref/chat/alpha.md"])
        harness.model.prepareForPresentation(source: .library)
        harness.model.panelIsVisible = { true }
        harness.model.setQuery("Arrival")

        await publishRecords([first, arrived], fetcher: fetcher, harness: harness)
        await harness.waitForModel { $0.listing.orderedIDs.contains("ref/chat/beta.md") }
        XCTAssertEqual(harness.model.selectedID, "ref/chat/alpha.md")
        XCTAssertEqual(harness.model.query, "Arrival")

        harness.model.panelDidHide()
        harness.model.panelIsVisible = { false }
        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.selectedID, "ref/chat/beta.md")
    }

    func testExpiredGraceJoinsAndResetsOnTheNextShow() async throws {
        let clock = TestClock()
        let fetcher = FakeRefsFetcher()
        let first = Self.arrivalRecord(path: "ref/chat/alpha.md", stem: "alpha")
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first])
        let harness = try makeRenameHarness(fetcher: fetcher, now: { clock.now })
        await settleLibrary(harness, ids: ["ref/chat/alpha.md"])
        harness.model.prepareForPresentation(source: .library)
        harness.model.panelIsVisible = { true }
        clock.now += RefsArrivalTracker.visibleGraceSeconds + 1

        let arrived = Self.arrivalRecord(
            path: "ref/chat/beta.md",
            stem: "beta",
            added: todayDateString()
        )
        await publishRecords([first, arrived], fetcher: fetcher, harness: harness)
        await harness.waitForModel { $0.listing.orderedIDs.contains("ref/chat/beta.md") }
        XCTAssertEqual(harness.model.selectedID, "ref/chat/alpha.md")
        XCTAssertEqual(harness.model.query, "")

        harness.model.panelDidHide()
        harness.model.panelIsVisible = { false }
        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.selectedID, "ref/chat/beta.md")
    }

    func testScanResultsShowSelectsJustScannedAndClearsPending() async throws {
        let fetcher = FakeRefsFetcher()
        let first = Self.arrivalRecord(path: "ref/chat/alpha.md", stem: "alpha")
        let created = Self.arrivalRecord(
            path: "ref/chat/beta.md",
            stem: "beta",
            added: todayDateString()
        )
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first])
        fetcher.scanResult = RefsScanResponse(
            ok: true,
            schemaVersion: 1,
            summary: RefsScanSummary(created: 1),
            notes: [RefsScanNote(action: "create", path: created.path, title: created.title)]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        await settleLibrary(harness, ids: ["ref/chat/alpha.md"])
        harness.model.prepareForPresentation()
        harness.model.panelIsVisible = { false }
        rememberNonDefaultView(harness.model, selected: "ref/chat/alpha.md")
        fetcher.listResponse = RefsListResponse(schemaVersion: 1, refs: [first, created])
        XCTAssertTrue(harness.model.perform(.scan))
        await harness.waitForScan()
        await settleLibrary(harness, ids: ["ref/chat/alpha.md", "ref/chat/beta.md"])

        harness.model.prepareForPresentation(source: .scanResults)
        XCTAssertEqual(harness.model.query, "")
        XCTAssertEqual(harness.model.listing.sections.first?.kind, .justScanned)
        XCTAssertEqual(harness.model.selectedID, "ref/chat/beta.md")

        rememberNonDefaultView(harness.model, selected: "ref/chat/beta.md")
        harness.model.prepareForPresentation(source: .library)
        XCTAssertEqual(harness.model.query, "Arrival")
        XCTAssertEqual(harness.model.scope, .chats)
    }

    private static func tabsSnapshot(
        _ items: [RefItem],
        vault: URL,
        frontmost: Bool,
        pageNumber: Int? = nil
    ) -> HighlightsTabsSnapshot {
        let tabs = items.enumerated().map { index, item in
            HighlightsTabsSnapshot.Tab(
                fileName: URL(fileURLWithPath: item.pdfPath).lastPathComponent,
                documentPath: index == 0 ? vault.appendingPathComponent(item.pdfPath).path : nil,
                isSelected: index == 0
            )
        }
        return HighlightsTabsSnapshot(
            windows: tabs.isEmpty
                ? []
                : [
                    HighlightsTabsSnapshot.Window(
                        isMain: true,
                        pageCaption: pageNumber.map { "p. \($0)/4" } ?? "p. 1/4",
                        pageNumber: pageNumber ?? 1,
                        tabs: tabs
                    )
                ],
            highlightsIsFrontmost: frontmost
        )
    }

    private static func tabsSnapshot(
        fileNames: [String],
        frontmost: Bool
    ) -> HighlightsTabsSnapshot {
        HighlightsTabsSnapshot(
            windows: fileNames.isEmpty
                ? []
                : [
                    HighlightsTabsSnapshot.Window(
                        isMain: true,
                        tabs: fileNames.enumerated().map { index, fileName in
                            HighlightsTabsSnapshot.Tab(
                                fileName: fileName,
                                isSelected: index == 0
                            )
                        }
                    )
                ],
            highlightsIsFrontmost: frontmost
        )
    }

    private static func pickerAnnotations() -> [RefsShowAnnotation] {
        [
            RefsShowAnnotation(
                pageLabel: "Page 11",
                kind: "highlight",
                quote: "Uncommented quote",
                link: "[[ref/chat/alpha#^h-1]]"
            ),
            RefsShowAnnotation(
                pageLabel: "Page 12",
                kind: "highlight",
                quote: "Commented quote",
                comment: "Keep this",
                link: "[[ref/chat/alpha#^h-2]]"
            ),
            RefsShowAnnotation(
                pageLabel: "Page 13",
                kind: "note",
                comment: "Standalone",
                link: "[[ref/chat/alpha#^n-1]]"
            ),
        ]
    }

    private static func twoNotes() -> [RefsShowAnnotation] {
        (1...2).map { index in
            RefsShowAnnotation(
                pageLabel: "\(index)",
                kind: "highlight",
                quote: "Quote \(index)",
                comment: "Comment \(index)"
            )
        }
    }

    // MARK: - Harness

    @MainActor
    fileprivate final class Harness {
        let library: RefsLibrary
        let model: RefsPanelModel
        let opener: FakeOpener
        let pasteboard: FakePasteboard
        let openLogStore: RefsOpenLogStore
        let vault: URL
        let highlightsURL: URL?
        nonisolated(unsafe) var dismissed = 0
        nonisolated(unsafe) var presented = 0
        nonisolated(unsafe) var represented = 0

        init(
            library: RefsLibrary,
            model: RefsPanelModel,
            opener: FakeOpener,
            pasteboard: FakePasteboard,
            openLogStore: RefsOpenLogStore,
            vault: URL,
            highlightsURL: URL?
        ) {
            self.library = library
            self.model = model
            self.opener = opener
            self.pasteboard = pasteboard
            self.openLogStore = openLogStore
            self.vault = vault
            self.highlightsURL = highlightsURL
        }

        func waitForSnapshot(ids: Set<String>? = nil) async {
            let deadline = Date().addingTimeInterval(15)
            while Date() < deadline {
                if library.hasSnapshot, library.lastSuccessAt != nil {
                    if let ids {
                        if Set(library.items.map(\.id)) == ids {
                            return
                        }
                    } else if !library.items.isEmpty {
                        return
                    }
                }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            XCTFail("snapshot not ready before timeout")
        }

        func waitForOpens(id: String, count: Int) async {
            let deadline = Date().addingTimeInterval(5)
            while Date() < deadline {
                if library.signals.opens.count(id) == count {
                    return
                }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            XCTFail("open not recorded before timeout")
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
            XCTFail(
                "\(label) not met before timeout: \(diagnosticSummary())",
                file: file,
                line: line
            )
        }

        func waitForGitBackfill(
            file: StaticString = #filePath,
            line: UInt = #line
        ) async {
            let deadline = Date().addingTimeInterval(15)
            while Date() < deadline {
                if hasPublishedGitBackfill {
                    // Let the model's coalesced publish settle
                    // before the caller mutates the snapshot.
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    if hasPublishedGitBackfill {
                        return
                    }
                }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            XCTFail(
                "git backfill not published before timeout: "
                    + "\(diagnosticSummary())",
                file: file,
                line: line
            )
        }

        var hasPublishedGitBackfill: Bool {
            let opened = library.item(id: "ref/blogs/small_opened.md")
            let book = library.item(id: "ref/books/small_book.md")
            return opened?.added == RefDay(year: 2026, month: 9, day: 11)
                && book?.added == RefDay(year: 2026, month: 8, day: 30)
                && opened?.addedAt != nil && book?.addedAt != nil
        }

        func diagnosticSummary() -> String {
            let libraryIDs = library.items.map(\.id).sorted()
            let listingIDs = model.listing.orderedIDs
            let unavailable = unavailableIDsSorted
            let tabs = String(describing: model.tabsState)
            let selected = model.selectedID ?? "nil"
            let preselected = model.tabsListing?.preselectedID ?? "nil"
            let current = model.tabsListing?.currentID ?? "nil"
            let refresh = String(describing: library.refreshState)
            let snapshotGen = library.snapshotRefreshGeneration
            let todayGen = library.todayRefreshGeneration
            let hasSnapshot = library.hasSnapshot
            let lastSuccess = library.lastSuccessAt.map { "\($0)" } ?? "nil"
            return "label state library=\(libraryIDs) listing=\(listingIDs) "
                + "unavailable=\(unavailable) tabs=\(tabs) "
                + "selected=\(selected) preselected=\(preselected) "
                + "current=\(current) refresh=\(refresh) "
                + "snapshotGen=\(snapshotGen) todayGen=\(todayGen) "
                + "hasSnapshot=\(hasSnapshot) lastSuccess=\(lastSuccess)"
        }

        var unavailableIDsSorted: [String] {
            Array(model.unavailableIDs).sorted()
        }

        func waitForPasteboard(containing string: String) async {
            let deadline = Date().addingTimeInterval(5)
            while Date() < deadline {
                if pasteboard.strings.contains(string) {
                    return
                }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            XCTFail("pasteboard did not contain \(string) before timeout")
        }

        func waitForScan() async {
            let deadline = Date().addingTimeInterval(15)
            while Date() < deadline {
                if model.scanNotice != nil, !model.isScanning {
                    return
                }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            XCTFail("scan did not finish before timeout")
        }

        func waitForScanStart() async {
            let deadline = Date().addingTimeInterval(5)
            while Date() < deadline {
                if model.isScanning {
                    return
                }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            XCTFail("scan did not start before timeout")
        }
    }

    private func makeHarness(
        highlightsURL: URL? = URL(fileURLWithPath: "/Applications/Highlights.app"),
        missing: Set<String> = [],
        environment: [String: String] = [:],
        tabsReader: FakeTabsReader? = nil,
        isAdHocSigned: Bool = false,
        now: @escaping () -> Date = { Date() },
        fetcher: RefsFetching? = nil
    ) throws -> Harness {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let vault = root.appendingPathComponent("vault")
        try FileManager.default.createDirectory(
            at: vault.appendingPathComponent("ref"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: vault.appendingPathComponent("lib"),
            withIntermediateDirectories: true
        )
        let openLogStore = RefsOpenLogStore(
            fileURL: root.appendingPathComponent("refs-open-log.json")
        )
        let resolvedFetcher: RefsFetching
        if let fetcher {
            resolvedFetcher = fetcher
        } else {
            resolvedFetcher = BobRefsFetcher(
                client: try bobClient(environment: environment)
            )
        }
        let library = RefsLibrary(
            fetcher: resolvedFetcher,
            snapshotStore: RefsSnapshotStore(
                fileURL: root.appendingPathComponent("refs-snapshot.json")
            ),
            openLogStore: openLogStore,
            newMarkStore: RefsNewMarkStore(
                fileURL: root.appendingPathComponent("refs-new-marks.json")
            ),
            vaultRoot: { vault },
            fileExists: { url in !missing.contains(where: { url.path.hasSuffix($0) }) },
            spotlight: FakeSpotlight(),
            now: now
        )
        let opener = FakeOpener()
        let pasteboard = FakePasteboard()
        let locator = FakeLocator(appURL: highlightsURL)
        let model = RefsPanelModel(
            library: library,
            opener: opener,
            highlights: locator,
            pasteboard: pasteboard,
            tabs: tabsReader.map { HighlightsTabsSession(reader: $0) },
            isAdHocSigned: { isAdHocSigned }
        )
        let harness = Harness(
            library: library,
            model: model,
            opener: opener,
            pasteboard: pasteboard,
            openLogStore: openLogStore,
            vault: vault,
            highlightsURL: highlightsURL
        )
        model.panelDismisser = { [weak harness] in harness?.dismissed += 1 }
        model.tabCloseDismisser = { [weak harness] in harness?.dismissed += 1 }
        model.panelPresenter = { [weak harness] in harness?.presented += 1 }
        // The error re-show path keeps every bit of panel state, like the
        // real coordinator-backed representer.
        model.panelRepresenter = { [weak harness] in harness?.represented += 1 }
        // Kick off the snapshot refresh every test waits for: nothing in the
        // model triggers one on its own.
        library.refresh(reason: .manual)
        return harness
    }

    private func makeRenameHarness(
        fetcher: FakeRefsFetcher,
        tabsReader: FakeTabsReader? = nil,
        now: @escaping () -> Date = { Date() }
    ) throws -> Harness {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let vault = root.appendingPathComponent("vault")
        try FileManager.default.createDirectory(
            at: vault.appendingPathComponent("ref"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: vault.appendingPathComponent("lib"),
            withIntermediateDirectories: true
        )
        let openLogStore = RefsOpenLogStore(
            fileURL: root.appendingPathComponent("refs-open-log.json")
        )
        let library = RefsLibrary(
            fetcher: fetcher,
            snapshotStore: RefsSnapshotStore(
                fileURL: root.appendingPathComponent("refs-snapshot.json")
            ),
            openLogStore: openLogStore,
            newMarkStore: RefsNewMarkStore(
                fileURL: root.appendingPathComponent("refs-new-marks.json")
            ),
            vaultRoot: { vault },
            fileExists: { _ in true },
            spotlight: FakeSpotlight(),
            now: now
        )
        let opener = FakeOpener()
        let pasteboard = FakePasteboard()
        let model = RefsPanelModel(
            library: library,
            opener: opener,
            highlights: FakeLocator(appURL: nil),
            pasteboard: pasteboard,
            tabs: tabsReader.map { HighlightsTabsSession(reader: $0) },
            now: now
        )
        let harness = Harness(
            library: library,
            model: model,
            opener: opener,
            pasteboard: pasteboard,
            openLogStore: openLogStore,
            vault: vault,
            highlightsURL: nil
        )
        model.tabCloseDismisser = { [weak harness] in harness?.dismissed += 1 }
        library.refresh(reason: .manual)
        return harness
    }

    private func makeLinkPickerHarness(openPicker: Bool = true) async throws -> Harness {
        let path = "ref/chat/example.md"
        let fetcher = FakeRefsFetcher()
        fetcher.codeResponse = try Self.codeResponse(path: path)
        fetcher.linksResponse = try Self.linksResponse(path: path)
        fetcher.listResponse = RefsListResponse(
            schemaVersion: 1,
            refs: [Self.renameRecord(path: path, stem: "example", sourceMarkdown: ".bob/src.md")]
        )
        let harness = try makeRenameHarness(fetcher: fetcher)
        harness.model.panelDismisser = { [weak harness] in harness?.dismissed += 1 }
        await harness.waitForSnapshot(ids: [path])
        harness.model.prepareForPresentation()
        harness.model.openCopyCard()
        await harness.waitForModel {
            guard let card = $0.copyCard else { return false }
            if case .loaded = card.links { return true }
            return false
        }
        guard openPicker else { return harness }
        harness.model.handleCopyCardKey(characters: "l", keyCode: 37, modifiers: [])
        await harness.waitForModel { $0.copyCard?.linkPicker != nil }
        return harness
    }

    private func bobClient(environment: [String: String]) throws -> BobProcessClient {
        BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
                .merging(environment) { _, override in override }
        )
    }

    private func todayLinkFixture(_ name: String) throws -> RefsTodayLinkResponse {
        try JSONDecoder().decode(
            RefsTodayLinkResponse.self,
            from: Data(contentsOf: harnessFixtureURL(name))
        )
    }

    private func showFixtureJSON(path: String, quote: String, count: Int) -> String {
        let annotations = (0..<count).map { index in
            #"{"kind":"highlight","quote":"\#(quote) \#(index)"}"#
        }.joined(separator: ",")
        return #"{"ok":true,"schema_version":1,"command":"ref show","refs":[{"path":"\#(path)","annotations":[\#(annotations)]}]}"#
    }

    private func showCount(_ recordURL: URL, path: String) -> Int {
        let record = (try? String(contentsOf: recordURL)) ?? ""
        return record.components(separatedBy: "argv=ref show \(path) -f json").count - 1
    }

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot =
            source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return
            packageRoot
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }

    private static func collisionListFixture() throws -> URL {
        let data = try Data(contentsOf: harnessFixtureURL("refs-list.json"))
        var document = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        var refs = document["refs"] as! [[String: Any]]
        refs[0]["source_pdf"] = "lib/chat/harness_engineering.pdf"
        refs[1]["source_pdf"] = "lib/papers/harness_engineering.pdf"
        document["refs"] = refs
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("json")
        try JSONSerialization.data(withJSONObject: document).write(to: url)
        return url
    }
}

extension RefsPanelModelTests.Harness {
    fileprivate func retireFixtureRow(path: String) throws {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot =
            source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(
            contentsOf: packageRoot.appendingPathComponent("Tests/Fixtures/refs-list.json")
        )
        var document = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let refs = (document["refs"] as! [[String: Any]]).filter {
            ($0["path"] as! String) != path
        }
        document["refs"] = refs
        let retired = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try JSONSerialization.data(withJSONObject: document).write(to: retired)
        library.setFetcher(
            BobRefsFetcher(
                client: try client(environment: [
                    "FAKE_BOB_REFS_LIST_FIXTURE": retired.path
                ]))
        )
    }

    fileprivate func client(environment: [String: String]) throws -> BobProcessClient {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot =
            source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return BobProcessClient(
            executablePath:
                packageRoot
                .appendingPathComponent("Tests/Fixtures/fake-bob")
                .path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
                .merging(environment) { _, override in override }
        )
    }

    /// Serves a `refs-list.json` variant with one row's `added` rewritten,
    /// so a refresh re-ranks from visibly new data.
    fileprivate func serveAddedVariant(path: String, added: String) throws {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot =
            source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(
            contentsOf: packageRoot.appendingPathComponent("Tests/Fixtures/refs-list.json")
        )
        var document = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let refs = (document["refs"] as! [[String: Any]]).map { row -> [String: Any] in
            guard (row["path"] as! String) == path else {
                return row
            }
            var edited = row
            edited["added"] = added
            edited["added_source"] = "created"
            return edited
        }
        document["refs"] = refs
        let variant = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try JSONSerialization.data(withJSONObject: document).write(to: variant)
        library.setFetcher(
            BobRefsFetcher(
                client: try client(environment: [
                    "FAKE_BOB_REFS_LIST_FIXTURE": variant.path
                ]))
        )
    }
}

struct BoundedGitGateTimeoutError: Error, Sendable {}

final class BoundedGitGate: @unchecked Sendable {
    private let lock = NSLock()
    private var released = false

    func release() {
        lock.withLock { released = true }
    }

    var isReleased: Bool {
        lock.withLock { released }
    }

    func wait(timeoutSeconds: TimeInterval = 15) async throws {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while true {
            if lock.withLock({ released }) {
                return
            }
            if Task.isCancelled {
                throw CancellationError()
            }
            if Date() >= deadline {
                throw BoundedGitGateTimeoutError()
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }
}

final class GatedGitFetcher: RefsFetching, @unchecked Sendable {
    private let base: RefsFetching
    private let gate: BoundedGitGate
    private let timeoutSeconds: TimeInterval

    init(
        wrapping base: RefsFetching,
        gate: BoundedGitGate,
        timeoutSeconds: TimeInterval = 15
    ) {
        self.base = base
        self.gate = gate
        self.timeoutSeconds = timeoutSeconds
    }

    func list(gitDates: Bool) async throws -> RefsListResponse {
        if gitDates {
            try await gate.wait(timeoutSeconds: timeoutSeconds)
        }
        return try await base.list(gitDates: gitDates)
    }

    func plan() async throws -> RefsPlanResponse {
        try await base.plan()
    }

    func show(path: String) async throws -> RefsShowResponse {
        try await base.show(path: path)
    }

    func code(path: String) async throws -> RefsCodeResponse {
        try await base.code(path: path)
    }

    func links(path: String) async throws -> RefsLinksResponse {
        try await base.links(path: path)
    }

    func scan() async throws -> RefsScanResponse {
        try await base.scan()
    }

    func rename(notePath: String, name: String) async throws -> RefsRenameResponse {
        try await base.rename(notePath: notePath, name: name)
    }

    func linkToToday(
        notePath: String,
        selector: RefsTodayLinkSelector,
        dryRun: Bool
    ) async throws -> RefsTodayLinkResponse {
        try await base.linkToToday(
            notePath: notePath,
            selector: selector,
            dryRun: dryRun
        )
    }

    func pull() async throws {
        try await base.pull()
    }
}

private func harnessFixtureURL(_ name: String) throws -> URL {
    let source = URL(fileURLWithPath: #filePath)
    let packageRoot =
        source
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let direct = packageRoot.appendingPathComponent("Tests/Fixtures/\(name)")
    guard FileManager.default.fileExists(atPath: direct.path) else {
        throw NSError(
            domain: "RefsPanelModelTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "missing fixture \(name)"]
        )
    }
    return direct
}

/// Today's date as `YYYY-MM-DD`, the `added` form `bob` emits.
private func todayDateString() -> String {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: Date())
}

/// A local `YYYY-MM-DD` that is `days` before today.
private func daysAgoDateString(_ days: Int) -> String {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(
        from: Date().addingTimeInterval(TimeInterval(-days * 86_400))
    )
}

private final class TestClock: @unchecked Sendable {
    var now = Date()
}

/// How many fake-bob invocations start with `prefix` in a record file.
private func argvCount(_ recordURL: URL, prefix: String) -> Int {
    let record = (try? String(contentsOf: recordURL)) ?? ""
    return record.components(separatedBy: prefix).count - 1
}

final class FakeOpener: RefsOpening, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var highlightsOpens: [(pdf: URL, app: URL)] = []
    private(set) var noteOpens: [URL] = []
    private(set) var taskOpens: [(url: URL, blockID: String?)] = []
    private(set) var reveals: [URL] = []
    private(set) var defaultAppOpens: [URL] = []
    var highlightsError: Error?
    var defaultAppError: Error?

    func openInHighlights(
        _ pdf: URL,
        app: URL,
        completion: @escaping (Error?) -> Void
    ) {
        lock.withLock { highlightsOpens.append((pdf, app)) }
        completion(highlightsError)
    }

    func openNote(_ url: URL) {
        lock.withLock { noteOpens.append(url) }
    }

    func openTask(_ url: URL, blockID: String?) {
        lock.withLock { taskOpens.append((url, blockID)) }
    }

    func reveal(_ url: URL) {
        lock.withLock { reveals.append(url) }
    }

    func openWithDefaultApp(_ url: URL, completion: @escaping (Error?) -> Void) {
        lock.withLock { defaultAppOpens.append(url) }
        completion(defaultAppError)
    }
}

struct FakeLocator: RefsHighlightsLocating, Sendable {
    var appURL: URL?

    func highlightsAppURL() -> URL? {
        appURL
    }
}

final class FakeTabsReader: HighlightsTabsReading, @unchecked Sendable {
    private let lock = NSLock()
    private var trusted: Bool
    private var nextResult: HighlightsTabsReadResult?
    private var defaultResult: HighlightsTabsReadResult = .failed("No fake result")
    private var selectResult: HighlightsTabSelectResult
    private var readDelayNanoseconds: UInt64
    private var closeResults: [HighlightsTabCloseResult] = []
    private var closeDelayNanoseconds: UInt64 = 0
    private var closedTargets: [HighlightsTabTarget] = []
    private var activeCloses = 0
    private var maxCloses = 0
    private var quitResult = true
    private var quits = 0
    private var reads = 0
    private var targets: [HighlightsTabTarget] = []

    init(
        isTrusted: Bool,
        selectResult: HighlightsTabSelectResult = .selected,
        readDelayNanoseconds: UInt64 = 0
    ) {
        trusted = isTrusted
        self.selectResult = selectResult
        self.readDelayNanoseconds = readDelayNanoseconds
    }

    var readCount: Int {
        lock.withLock { reads }
    }

    var selectedTargets: [HighlightsTabTarget] {
        lock.withLock { targets }
    }

    var closeTargets: [HighlightsTabTarget] {
        lock.withLock { closedTargets }
    }

    var maxConcurrentCloses: Int {
        lock.withLock { maxCloses }
    }

    var quitCount: Int {
        lock.withLock { quits }
    }

    func setNextResult(_ result: HighlightsTabsReadResult) {
        lock.withLock {
            nextResult = result
        }
    }

    func setReadDelay(_ delay: UInt64) {
        lock.withLock {
            readDelayNanoseconds = delay
        }
    }

    func setNextCloseResults(_ results: [HighlightsTabCloseResult]) {
        lock.withLock {
            closeResults = results
        }
    }

    func setCloseDelay(_ delay: UInt64) {
        lock.withLock {
            closeDelayNanoseconds = delay
        }
    }

    func isTrusted() -> Bool {
        lock.withLock { trusted }
    }

    func requestTrust() {
        lock.withLock {
            trusted = true
        }
    }

    func read() async -> HighlightsTabsReadResult {
        let (result, delay) = lock.withLock { () -> (HighlightsTabsReadResult, UInt64) in
            reads += 1
            let result = nextResult ?? defaultResult
            nextResult = nil
            return (result, readDelayNanoseconds)
        }
        if delay > 0 {
            try? await Task.sleep(nanoseconds: delay)
        }
        return result
    }

    func select(_ target: HighlightsTabTarget) async -> HighlightsTabSelectResult {
        lock.withLock {
            targets.append(target)
            return selectResult
        }
    }

    func close(_ target: HighlightsTabTarget) async -> HighlightsTabCloseResult {
        let (result, delay) = lock.withLock { () -> (HighlightsTabCloseResult, UInt64) in
            closedTargets.append(target)
            activeCloses += 1
            maxCloses = max(maxCloses, activeCloses)
            let result =
                closeResults.isEmpty
                ? HighlightsTabCloseResult.failed("No fake close result")
                : closeResults.removeFirst()
            return (result, closeDelayNanoseconds)
        }
        if delay > 0 {
            try? await Task.sleep(nanoseconds: delay)
        }
        lock.withLock {
            activeCloses -= 1
        }
        return result
    }

    func quitIfNoDocuments() async -> Bool {
        lock.withLock {
            quits += 1
            return quitResult
        }
    }
}

private actor TodayLinkResponseGate {
    private var requestCount = 0
    private var pending: [Int: CheckedContinuation<RefsTodayLinkResponse, Error>] = [:]
    private var completed: Set<Int> = []

    func respond() async throws -> RefsTodayLinkResponse {
        let index = requestCount
        requestCount += 1
        do {
            let response = try await withCheckedThrowingContinuation { continuation in
                pending[index] = continuation
            }
            markCompleted(index)
            return response
        } catch {
            markCompleted(index)
            throw error
        }
    }

    @discardableResult
    func waitForRequests(
        _ count: Int,
        timeout: Duration = .seconds(5),
        file: StaticString = #filePath,
        line: UInt = #line
    ) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while requestCount < count {
            guard ContinuousClock.now < deadline else {
                XCTFail("expected \(count) today-link requests before timeout", file: file, line: line)
                return false
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return true
    }

    @discardableResult
    func waitForCompletion(
        _ index: Int,
        timeout: Duration = .seconds(5),
        file: StaticString = #filePath,
        line: UInt = #line
    ) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while !completed.contains(index) {
            guard ContinuousClock.now < deadline else {
                XCTFail(
                    "today-link request \(index) did not complete before timeout", file: file, line: line)
                return false
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return true
    }

    @discardableResult
    func resolve(
        _ index: Int,
        with result: Result<RefsTodayLinkResponse, Error>,
        timeout: Duration = .seconds(5),
        file: StaticString = #filePath,
        line: UInt = #line
    ) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while pending[index] == nil {
            guard ContinuousClock.now < deadline else {
                XCTFail(
                    "today-link request \(index) was not ready to resolve before timeout", file: file,
                    line: line)
                return false
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        pending.removeValue(forKey: index)?.resume(with: result)
        return true
    }

    private func markCompleted(_ index: Int) {
        completed.insert(index)
    }
}
