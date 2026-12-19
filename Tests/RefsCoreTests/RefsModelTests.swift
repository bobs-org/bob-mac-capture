import Foundation
import XCTest

@testable import CaptureCore
@testable import RefsCore

/// Model tests: kind/state/scope tables, the blocked overlay, RefDay,
/// disambiguators, parent labels, git-date merging, and snapshot filtering.
final class RefsModelTests: XCTestCase {
    func testKindMappingTable() {
        XCTAssertEqual(RefKind(refType: "chat"), .chat)
        XCTAssertEqual(RefKind(refType: "papers"), .paper)
        XCTAssertEqual(RefKind(refType: "blogs"), .article)
        XCTAssertEqual(RefKind(refType: "docs"), .doc)
        XCTAssertEqual(RefKind(refType: "books"), .book)
        XCTAssertEqual(RefKind(refType: "slides"), .slides)
        XCTAssertEqual(RefKind(refType: "podcasts"), .podcast)
        XCTAssertEqual(RefKind(refType: "meetings"), .meeting)
        XCTAssertEqual(RefKind(refType: "videos"), .video)
        XCTAssertEqual(RefKind(refType: "podcast"), .other(raw: "podcast"))
        XCTAssertEqual(RefKind(refType: "code"), .other(raw: "code"))
        XCTAssertEqual(RefKind(refType: nil), .other(raw: nil))

        XCTAssertEqual(RefKind.chat.label, "Chat")
        XCTAssertEqual(RefKind.paper.label, "Paper")
        XCTAssertEqual(RefKind.article.label, "Article")
        XCTAssertEqual(RefKind.doc.label, "Doc")
        XCTAssertEqual(RefKind.book.label, "Book")
        XCTAssertEqual(RefKind.slides.label, "Slides")
        XCTAssertEqual(RefKind.podcast.label, "Podcast")
        XCTAssertEqual(RefKind.meeting.label, "Meeting")
        XCTAssertEqual(RefKind.video.label, "Video")
        XCTAssertEqual(RefKind(refType: "code").label, "Code")
        XCTAssertEqual(RefKind(refType: nil).label, "Reference")

        XCTAssertEqual(RefKind.chat.symbolName, "bubble.left.and.bubble.right")
        XCTAssertEqual(RefKind.paper.symbolName, "graduationcap")
        XCTAssertEqual(RefKind.article.symbolName, "newspaper")
        XCTAssertEqual(RefKind.doc.symbolName, "book.closed")
        XCTAssertEqual(RefKind.book.symbolName, "books.vertical")
        XCTAssertEqual(RefKind.slides.symbolName, "rectangle.on.rectangle")
        XCTAssertEqual(RefKind.podcast.symbolName, "mic")
        XCTAssertEqual(RefKind.meeting.symbolName, "person.2.fill")
        XCTAssertEqual(RefKind.video.symbolName, "play.rectangle.fill")
        XCTAssertEqual(RefKind(refType: "code").symbolName, "doc")
    }

    func testKindScopeMapping() {
        XCTAssertEqual(RefKind.chat.scope, .chats)
        XCTAssertEqual(RefKind.paper.scope, .papers)
        XCTAssertEqual(RefKind.article.scope, .articles)
        XCTAssertEqual(RefKind.doc.scope, .docs)
        XCTAssertEqual(RefKind.meeting.scope, .meetings)
        XCTAssertNil(RefKind.book.scope)
        XCTAssertNil(RefKind.slides.scope)
        XCTAssertNil(RefKind.podcast.scope)
        XCTAssertNil(RefKind.video.scope)
        XCTAssertNil(RefKind(refType: "code").scope)
        XCTAssertNil(RefKind(refType: nil).scope)
    }

    func testBookKindWordsIncludeCommonAudiobookSearchTerms() {
        XCTAssertEqual(RefsText.kindWords(.book), ["book", "books", "audiobook", "audible"])
    }

    func testScopeContains() {
        XCTAssertTrue(RefScope.all.contains(.book))
        XCTAssertTrue(RefScope.chats.contains(.chat))
        XCTAssertFalse(RefScope.chats.contains(.paper))
        XCTAssertTrue(RefScope.papers.contains(.paper))
        XCTAssertTrue(RefScope.articles.contains(.article))
        XCTAssertFalse(RefScope.articles.contains(.doc))
        XCTAssertTrue(RefScope.docs.contains(.doc))
        XCTAssertTrue(RefScope.meetings.contains(.meeting))
        XCTAssertFalse(RefScope.meetings.contains(.doc))
        XCTAssertFalse(RefScope.docs.contains(.other(raw: "code")))
        XCTAssertTrue(RefScope.all.contains(.podcast))
        XCTAssertFalse(RefScope.articles.contains(.podcast))
        // Unfiltered library visibility: videos appear in Bob Refs All
        // alongside books and podcasts.
        XCTAssertTrue(RefScope.all.contains(.video))
        XCTAssertFalse(RefScope.articles.contains(.video))
        XCTAssertEqual(
            RefsText.kindWords(.video),
            ["video", "videos", "youtube", "yt", "short", "shorts"]
        )
        XCTAssertEqual(RefScope.all.label, "All")
        XCTAssertEqual(RefScope.meetings.label, "Meetings")
        XCTAssertEqual(RefScope.allCases.map(\.rawValue), [1, 2, 3, 4, 5, 6])
    }

    func testStatusMappingTable() {
        XCTAssertEqual(RefState(status: "wip", readingState: nil), .reading)
        XCTAssertEqual(RefState(status: "next", readingState: nil), .next)
        XCTAssertEqual(RefState(status: "ready", readingState: nil), .ready)
        XCTAssertEqual(RefState(status: "read", readingState: nil), .read)
        XCTAssertEqual(RefState(status: "abandoned", readingState: nil), .dropped)
    }

    func testUnknownStatusFallsBackToReadingState() {
        XCTAssertEqual(RefState(status: "legacy", readingState: "queued"), .ready)
        XCTAssertEqual(RefState(status: nil, readingState: "started"), .reading)
        XCTAssertEqual(RefState(status: nil, readingState: "queued"), .ready)
        XCTAssertEqual(RefState(status: nil, readingState: "finished"), .read)
        XCTAssertEqual(RefState(status: nil, readingState: "dropped"), .dropped)
        XCTAssertEqual(RefState(status: nil, readingState: "mysterious"), .unknown)
        XCTAssertEqual(RefState(status: nil, readingState: nil), .unknown)
    }

    func testBlockedIsAnOverlayOnTheLane() throws {
        let items = try goldenItems()
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })

        let blockedNext = try XCTUnwrap(byID["ref/docs/next_blocked_runbook.md"])
        XCTAssertTrue(blockedNext.isBlocked)
        XCTAssertEqual(blockedNext.state, .next)

        let blockedReady = try XCTUnwrap(byID["ref/blogs/ready_blocked_post.md"])
        XCTAssertTrue(blockedReady.isBlocked)
        XCTAssertEqual(blockedReady.state, .ready)

        XCTAssertFalse(try XCTUnwrap(byID["ref/chat/next_migration.md"]).isBlocked)
    }

    func testRefDayParsingComparisonAndValidation() {
        XCTAssertEqual(
            RefDay(parsing: "2026-10-08"),
            RefDay(year: 2026, month: 10, day: 8)
        )
        XCTAssertLessThan(
            RefDay(parsing: "2026-10-07")!,
            RefDay(parsing: "2026-10-08")!
        )
        XCTAssertNil(RefDay(parsing: "2026-13-01"))
        XCTAssertNil(RefDay(parsing: "2026-02-30"))
        XCTAssertNil(RefDay(parsing: "2023-02-29"))
        XCTAssertNotNil(RefDay(parsing: "2024-02-29"))
        XCTAssertNil(RefDay(parsing: "not-a-date"))
        XCTAssertNil(RefDay(parsing: "2026-1-1"))
        XCTAssertEqual(RefDay(year: 2026, month: 10, day: 8).isoString, "2026-10-08")
    }

    func testTitleDisambiguatorMarksOnlyCollisions() throws {
        let items = try goldenItems()
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })

        XCTAssertEqual(
            try XCTUnwrap(byID["ref/chat/same_title_a.md"]).titleDisambiguator,
            "same_title_a"
        )
        XCTAssertEqual(
            try XCTUnwrap(byID["ref/blogs/same_title_b.md"]).titleDisambiguator,
            "same_title_b"
        )
        XCTAssertNil(
            try XCTUnwrap(byID["ref/chat/omnigent_review_notes.md"]).titleDisambiguator
        )
    }

    func testParentLabelStripsBracketsAndRefSuffix() {
        XCTAssertEqual(parentLabel(parent: "obsidian_ref"), "obsidian")
        XCTAssertEqual(parentLabel(parent: "[[obsidian_ref]]"), "obsidian")
        XCTAssertEqual(parentLabel(parent: "plain"), "plain")
        XCTAssertNil(parentLabel(parent: nil))
    }

    func testV2ParentKeepsTheRealRoute() throws {
        let items = try v2Items()
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })

        XCTAssertEqual(
            try XCTUnwrap(byID["ref/chat/first_essay.md"]).parentLabel,
            "sase"
        )
        XCTAssertEqual(
            try XCTUnwrap(byID["ref/chat/frozen_tracker.md"]).parentLabel,
            "obsidian"
        )
    }

    func testV2ItemsCarryTheirLocatedTask() throws {
        let items = try v2Items()
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })

        let live = try XCTUnwrap(byID["ref/chat/first_essay.md"])
        XCTAssertEqual(live.task?.path, "sase.md")
        XCTAssertEqual(live.task?.blockID, "ref-first-essay")
        XCTAssertFalse(live.task?.archived ?? true)

        let archived = try XCTUnwrap(byID["ref/papers/finished_paper.md"])
        XCTAssertTrue(archived.task?.archived ?? false)
    }

    func testIsV2TaskComparesResidenceAgainstTheNote() {
        XCTAssertTrue(
            RefItem.isV2Task(
                RefTask(path: "sase.md", blockID: "ref-x"),
                for: "ref/chat/x.md"
            )
        )
        XCTAssertFalse(
            RefItem.isV2Task(
                RefTask(path: "ref/chat/x.md", blockID: "ref"),
                for: "ref/chat/x.md"
            )
        )
        XCTAssertFalse(RefItem.isV2Task(nil, for: "ref/chat/x.md"))
    }

    func v2Items() throws -> [RefItem] {
        let response = try JSONDecoder().decode(
            RefsListResponse.self,
            from: Self.fixtureData("refs-list-v2.json")
        )
        return RefsCatalog.items(
            from: RefsSnapshot(
                fetchedAt: Date(timeIntervalSince1970: 1),
                records: response.refs
            )
        )
    }

    func parentLabel(parent: String?, task: RefTask? = nil) -> String? {
        RefItem.parentLabel(from: RefRecord(
            path: "ref/chat/x.md",
            link: "[[ref/chat/x]]",
            title: "X",
            parent: parent,
            task: task
        ))
    }

    func testBacktickTitleParsesToCodeSegments() throws {
        let items = try goldenItems()
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let item = try XCTUnwrap(byID["ref/chat/backtick_heuristics.md"])

        XCTAssertEqual(item.rawTitle, "`%auto` Heuristics: When to Split Epics")
        XCTAssertEqual(item.title.text, "%auto Heuristics: When to Split Epics")
        XCTAssertTrue(item.title.segments.contains { $0.kind == .code })
        XCTAssertEqual(item.stem, "backtick_heuristics")
    }

    func testGitAddedMergesOnlyIntoDatelessRows() {
        let dated = RefRecord(
            path: "ref/chat/dated.md",
            link: "[[ref/chat/dated]]",
            title: "Dated",
            added: "2026-10-01",
            addedSource: "created",
            sourcePDF: "lib/chat/dated.pdf"
        )
        let dateless = RefRecord(
            path: "ref/chat/dateless.md",
            link: "[[ref/chat/dateless]]",
            title: "Dateless",
            sourcePDF: "lib/chat/dateless.pdf"
        )
        let git = ["ref/chat/dated.md": "2026-09-01", "ref/chat/dateless.md": "2026-09-02"]

        let datedItem = RefItem.make(from: dated, gitAddedDates: git)!
        XCTAssertEqual(datedItem.added, RefDay(year: 2026, month: 10, day: 1))
        XCTAssertEqual(datedItem.addedSource, "created")
        XCTAssertFalse(datedItem.addedIsApproximate)

        let datelessItem = RefItem.make(from: dateless, gitAddedDates: git)!
        XCTAssertEqual(datelessItem.added, RefDay(year: 2026, month: 9, day: 2))
        XCTAssertEqual(datelessItem.addedSource, "git")
        XCTAssertTrue(datelessItem.addedIsApproximate)
    }

    func testGitAddedInPlainListIsApproximate() {
        let record = RefRecord(
            path: "ref/chat/g.md",
            link: "[[ref/chat/g]]",
            title: "G",
            added: "2026-09-02",
            addedSource: "git",
            sourcePDF: "lib/chat/g.pdf"
        )
        let item = RefItem.make(from: record, gitAddedDates: [:])!
        XCTAssertEqual(item.added, RefDay(year: 2026, month: 9, day: 2))
        XCTAssertEqual(item.addedSource, "git")
        XCTAssertTrue(item.addedIsApproximate)
    }

    func testGitFinishedIsIgnored() {
        let record = RefRecord(
            path: "ref/chat/x.md",
            link: "[[ref/chat/x]]",
            title: "X",
            finished: "2026-01-15",
            finishedSource: "git",
            sourcePDF: "lib/chat/x.pdf"
        )

        XCTAssertNil(RefItem.make(from: record, gitAddedDates: [:])!.finished)
    }

    func testNonGitFinishedSurvives() {
        let record = RefRecord(
            path: "ref/chat/x.md",
            link: "[[ref/chat/x]]",
            title: "X",
            finished: "2026-10-03",
            finishedSource: "ref_task",
            sourcePDF: "lib/chat/x.pdf"
        )

        XCTAssertEqual(
            RefItem.make(from: record, gitAddedDates: [:])!.finished,
            RefDay(year: 2026, month: 10, day: 3)
        )
    }

    func testCatalogFiltersUnsafeAndMissingPDFs() {
        func record(path: String, pdf: String?) -> RefRecord {
            RefRecord(
                path: path,
                link: "[[\(path)]]",
                title: path,
                sourcePDF: pdf
            )
        }
        let snapshot = RefsSnapshot(
            fetchedAt: Date(timeIntervalSince1970: 1),
            records: [
                record(path: "ref/chat/ok.md", pdf: "lib/chat/ok.pdf"),
                record(path: "ref/chat/empty.md", pdf: ""),
                record(path: "ref/chat/missing.md", pdf: nil),
                record(path: "ref/chat/absolute.md", pdf: "/tmp/evil.pdf"),
                record(path: "ref/chat/traversal.md", pdf: "lib/../evil.pdf"),
            ]
        )

        let items = RefsCatalog.items(from: snapshot)

        XCTAssertEqual(items.map(\.id), ["ref/chat/ok.md"])
    }

    func testCatalogSortsByID() throws {
        let items = try goldenItems()
        let ids = items.map(\.id)

        XCTAssertEqual(ids, ids.sorted())
        XCTAssertEqual(ids.first, "ref/blogs/blog00_review.md")
    }

    func testIsAgentReportFollowsOrigin() {
        let report = RefRecord(
            path: "ref/chat/x.md",
            link: "[[ref/chat/x]]",
            title: "X",
            origin: "agent-report",
            sourcePDF: "lib/chat/x.pdf"
        )
        let other = RefRecord(
            path: "ref/chat/y.md",
            link: "[[ref/chat/y]]",
            title: "Y",
            sourcePDF: "lib/chat/y.pdf"
        )

        XCTAssertTrue(RefItem.make(from: report, gitAddedDates: [:])!.isAgentReport)
        XCTAssertFalse(RefItem.make(from: other, gitAddedDates: [:])!.isAgentReport)
    }

    func testAgentMappingKeepsNameAndDropsUnsafeURL() throws {
        let response = try JSONDecoder().decode(
            RefsListResponse.self,
            from: Self.fixtureData("refs-list-agent.json")
        )
        let items = RefsCatalog.items(
            from: RefsSnapshot(
                fetchedAt: Date(timeIntervalSince1970: 1),
                records: response.refs
            )
        )
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        XCTAssertEqual(items.count, 5)

        // Neither field: nils, source actions unchanged.
        let plain = try XCTUnwrap(byID["ref/papers/plain_paper.md"])
        XCTAssertNil(plain.agentName)
        XCTAssertNil(plain.agentURL)
        XCTAssertNil(plain.agentPageURL)
        XCTAssertNil(plain.agentHost)

        // Name only: URL stays nil but the row and name survive.
        let nameOnly = try XCTUnwrap(byID["ref/chat/name_only_report.md"])
        XCTAssertEqual(nameOnly.agentName, "research.9n.final")
        XCTAssertNil(nameOnly.agentURL)
        XCTAssertNil(nameOnly.agentPageURL)

        // Valid pair: both survive with host.
        let paired = try XCTUnwrap(byID["ref/chat/paired_report.md"])
        XCTAssertEqual(paired.agentName, "research.9n.final")
        XCTAssertEqual(
            paired.agentURL,
            "https://github.com/bobs-org/bob-cli--agents/blob/main/agents/bbugyi200.apollo.research.9n.final/README.md"
        )
        XCTAssertEqual(paired.agentPageURL?.host, "github.com")
        XCTAssertEqual(paired.agentHost, "github.com")

        // Malformed URL: name kept, URL dropped, row kept.
        let bad = try XCTUnwrap(byID["ref/chat/bad_url_report.md"])
        XCTAssertEqual(bad.agentName, "research.9n.linker")
        XCTAssertNil(bad.agentURL)
        XCTAssertNil(bad.agentPageURL)

        // Simultaneous source and agent URLs: both intact.
        let both = try XCTUnwrap(byID["ref/blogs/both_urls_post.md"])
        XCTAssertEqual(both.urls, ["https://example.com/post"])
        XCTAssertEqual(both.agentName, "solo.1")
        XCTAssertEqual(both.agentURL, "https://example.com/agents/solo.1")
        XCTAssertEqual(both.agentHost, "example.com")
    }

    func testAgentValidationRejectsUnsafeURLs() {
        XCTAssertNil(RefItem.validatedAgentURL(nil))
        XCTAssertNil(RefItem.validatedAgentURL(""))
        XCTAssertNil(RefItem.validatedAgentURL("nota url"))
        XCTAssertNil(RefItem.validatedAgentURL("ftp://example.com/x"))
        XCTAssertNil(RefItem.validatedAgentURL("https://user@example.com/x"))
        XCTAssertNil(RefItem.validatedAgentURL("https://example.com/white space"))
        XCTAssertNil(RefItem.validatedAgentURL("https://example.com/back\\slash"))
        XCTAssertNil(RefItem.validatedAgentURL("https://example.com/bad%2Gescape"))
        XCTAssertEqual(
            RefItem.validatedAgentURL("https://Example.com/Case%2fPath?q=X#Part"),
            "https://Example.com/Case%2fPath?q=X#Part"
        )
    }

    func testDuplicateTitlesPreserveAgentAttribution() throws {
        let left = RefRecord(
            path: "ref/chat/dup_a.md",
            link: "[[ref/chat/dup_a]]",
            title: "Same Title",
            sourcePDF: "lib/chat/dup_a.pdf",
            agent: "research.9n.final",
            agentURL: "https://example.com/agents/final"
        )
        let right = RefRecord(
            path: "ref/chat/dup_b.md",
            link: "[[ref/chat/dup_b]]",
            title: "Same Title",
            sourcePDF: "lib/chat/dup_b.pdf"
        )
        let items = RefsCatalog.items(
            from: RefsSnapshot(
                fetchedAt: Date(timeIntervalSince1970: 1),
                records: [left, right]
            )
        )
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let dupA = try XCTUnwrap(byID["ref/chat/dup_a.md"])
        let dupB = try XCTUnwrap(byID["ref/chat/dup_b.md"])
        XCTAssertEqual(dupA.titleDisambiguator, "dup_a")
        XCTAssertEqual(dupB.titleDisambiguator, "dup_b")
        XCTAssertEqual(dupA.agentName, "research.9n.final")
        XCTAssertEqual(dupA.agentURL, "https://example.com/agents/final")
        XCTAssertNil(dupB.agentName)
        XCTAssertNil(dupB.agentURL)
    }

    func testPathsNeedingGitDates() throws {
        let response = try JSONDecoder().decode(
            RefsListResponse.self,
            from: Self.fixtureData("refs-list.json")
        )
        let snapshot = RefsSnapshot(
            fetchedAt: Date(timeIntervalSince1970: 1),
            records: response.refs
        )

        XCTAssertEqual(
            Set(snapshot.pathsNeedingGitDates),
            ["ref/blogs/small_opened.md", "ref/books/small_book.md"]
        )
    }

    func goldenItems() throws -> [RefItem] {
        let response = try JSONDecoder().decode(
            RefsListResponse.self,
            from: Self.fixtureData("refs-list-golden.json")
        )
        return RefsCatalog.items(
            from: RefsSnapshot(
                fetchedAt: Date(timeIntervalSince1970: 1),
                records: response.refs,
                gitAddedDates: ["ref/chat/git_added_note.md": "2026-09-02"]
            )
        )
    }

    static func fixtureData(_ name: String) throws -> Data {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot = source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try Data(
            contentsOf: packageRoot.appendingPathComponent("Tests/Fixtures/\(name)")
        )
    }

    func testReadingTaskPathReturnsSafePathsOnly() {
        func item(task: RefTask?) -> RefItem {
            RefItem(
                id: "ref/chat/x.md",
                link: "[[ref/chat/x]]",
                rawTitle: "X",
                stem: "x",
                kind: .chat,
                state: .ready,
                isBlocked: false,
                pdfPath: "lib/chat/x.pdf",
                task: task
            )
        }
        XCTAssertEqual(
            item(task: RefTask(path: "sase.md", blockID: "ref-attention")).readingTaskPath,
            "sase.md"
        )
        XCTAssertEqual(
            item(task: RefTask(path: "done/sase_done.md", blockID: "ref-attention")).readingTaskPath,
            "done/sase_done.md"
        )
        XCTAssertEqual(
            item(task: RefTask(path: "ref/chat/x.md", blockID: "ref")).readingTaskPath,
            "ref/chat/x.md"
        )
        XCTAssertNil(item(task: nil).readingTaskPath)
        XCTAssertNil(item(task: RefTask(path: "", blockID: nil)).readingTaskPath)
        XCTAssertNil(item(task: RefTask(path: "/abs.md", blockID: nil)).readingTaskPath)
        XCTAssertNil(item(task: RefTask(path: "../outside.md", blockID: nil)).readingTaskPath)
        XCTAssertNil(item(task: RefTask(path: "a/../b.md", blockID: nil)).readingTaskPath)
    }
}
