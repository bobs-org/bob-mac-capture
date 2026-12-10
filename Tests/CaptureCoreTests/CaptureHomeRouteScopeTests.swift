import XCTest

@testable import CaptureCore

/// Task-home route scopes (`@4` leaf projects, `@5` root notes, `@6`
/// projects, `@7` areas). Fixtures (`Tests/Fixtures/home-scope-*.json`) come
/// from a real Bob through `Scripts/generate-home-scope-fixtures.sh`; see
/// `home-scope-fixtures-README.md` for the vault and configs. The older
/// `route-scope-*` fixtures stay frozen at a Bob without the header fields.
final class CaptureHomeRouteScopeTests: XCTestCase {
    // MARK: - Decoding

    func testHomeKindsDecodeOnTheExistingTypes() throws {
        let expected: [(String, String, String, String, String)] = [
            (
                "home-scope-complete-leaf-bare.json", "4", "leaf", "Leaf projects",
                "Projects that report under another project"
            ),
            (
                "home-scope-complete-root-bare.json", "5", "root", "Root notes",
                "Areas and root projects: the homes Bob reports by"
            ),
            (
                "home-scope-complete-project-bare.json", "6", "project", "Projects",
                "Every open project note"
            ),
            (
                "home-scope-complete-area-bare.json", "7", "area", "Areas",
                "Every area note, inboxes included"
            ),
        ]
        for (fixture, key, kind, label, description) in expected {
            let response = try completion(fixture)
            let scope = try XCTUnwrap(response.routeScope, fixture)
            XCTAssertEqual(response.context, "route", fixture)
            XCTAssertEqual(scope.key, key, fixture)
            XCTAssertEqual(scope.kind, kind, fixture)
            XCTAssertEqual(scope.label, label, fixture)
            XCTAssertEqual(scope.description, description, fixture)
            XCTAssertEqual(scope.legend, Self.fullLegend, fixture)
            XCTAssertFalse(response.candidates.isEmpty, fixture)
            XCTAssertNotNil(CaptureRouteScopeMenuPresentation(response: response), fixture)
        }
    }

    func testBroaderNamesOnlyTheConfiguredSupersetDigit() throws {
        XCTAssertEqual(
            try completion("home-scope-complete-leaf-bare.json").routeScope?.broader,
            CaptureCompletionRouteScopeLegendEntry(key: "6", label: "Projects")
        )
        XCTAssertEqual(
            try completion("home-scope-complete-area-bare.json").routeScope?.broader,
            CaptureCompletionRouteScopeLegendEntry(key: "5", label: "Root notes")
        )
        XCTAssertNil(try completion("home-scope-complete-root-bare.json").routeScope?.broader)
        XCTAssertNil(try completion("home-scope-complete-project-bare.json").routeScope?.broader)
        // With `project` unconfigured, `leaf` has no broader digit and the
        // legend lists only the two configured scopes.
        let partial = try XCTUnwrap(
            try completion("home-scope-complete-leaf-empty-partial.json").routeScope
        )
        XCTAssertNil(partial.broader)
        XCTAssertEqual(
            partial.legend,
            [
                CaptureCompletionRouteScopeLegendEntry(key: "4", label: "Leaf projects"),
                CaptureCompletionRouteScopeLegendEntry(key: "5", label: "Root notes"),
            ]
        )
    }

    func testHomeRowsDecodeRoleBreadcrumbSummaryAndStatus() throws {
        let leaves = try completion("home-scope-complete-leaf-bare.json").candidates
        let monitor = try XCTUnwrap(leaves.first { $0.route == "sase_monitor" })
        XCTAssertEqual(monitor.kind, "project")
        XCTAssertEqual(monitor.role, "leaf")
        XCTAssertEqual(monitor.breadcrumb, ["dev", "sase"])
        XCTAssertEqual(monitor.summary, "Watch long commands without blocking a turn")
        XCTAssertEqual(monitor.status, "wip")
        XCTAssertEqual(monitor.label, "sase_monitor.md")
        XCTAssertNil(monitor.recordContinuation)
        XCTAssertEqual(Set(leaves.compactMap(\.role)), ["leaf"])

        let projects = try completion("home-scope-complete-project-bare.json").candidates
        XCTAssertEqual(
            projects.filter { $0.role == "root" }.map(\.route),
            ["bob", "job_2026", "sase", "sase_blog"]
        )
        XCTAssertEqual(
            projects.first { $0.route == "sase_blog_post-2027" }?.breadcrumb,
            ["dev", "sase", "sase_blog"])

        let areas = try completion("home-scope-complete-area-bare.json").candidates
        XCTAssertEqual(areas.map(\.route), ["mac_inbox", "cash", "dev", "job"])
        XCTAssertEqual(areas.map(\.kind), ["inbox", "area", "area", "area"])
        // `@7` never pays for the role pass; top-level areas have no crumbs.
        XCTAssertTrue(areas.allSatisfy { $0.role == nil && $0.breadcrumb == nil })
    }

    func testOlderAndMalformedHeaderFieldsDecodeAsAbsent() throws {
        // Frozen fixture from a Bob that predates the header fields.
        let older = try XCTUnwrap(try completion("route-scope-complete-album-bare.json").routeScope)
        XCTAssertNil(older.description)
        XCTAssertNil(older.broader)
        XCTAssertEqual(older.legend, [])
        XCTAssertNil(try completion("route-scope-complete-album-bare.json").candidates[0].role)

        let malformed = try decodeCompletionJSON(
            #"{"ok":true,"grammar":48,"cursor":2,"replacement":{"start":1,"end":2},"#
                + #""context":"route","candidates":[{"replacement":"x","route":"x","#
                + #""kind":"project","role":7}],"route_scope":{"key":"4","kind":"leaf","#
                + #""label":"Leaf projects","description":5,"broader":"6","legend":{"key":"4"}}}"#
        )
        let scope = try XCTUnwrap(malformed.routeScope)
        XCTAssertEqual(scope.key, "4")
        XCTAssertEqual(scope.kind, "leaf")
        XCTAssertEqual(scope.label, "Leaf projects")
        XCTAssertNil(scope.description)
        XCTAssertNil(scope.broader)
        XCTAssertEqual(scope.legend, [])
        XCTAssertNil(malformed.candidates[0].role)
    }

    // MARK: - Header presentation

    func testHeaderShowsBobsDescriptionAndLegendWithTheTypedDigitActive() throws {
        let presentation = try presentation("home-scope-complete-leaf-bare.json")
        XCTAssertEqual(presentation.title, "Leaf projects")
        XCTAssertEqual(presentation.description, "Projects that report under another project")
        XCTAssertEqual(presentation.legend.map(\.key), ["1", "2", "3", "4", "5", "6", "7"])
        XCTAssertEqual(presentation.legend.filter(\.isActive).map(\.key), ["4"])
        XCTAssertEqual(
            presentation.legendText,
            "1 Albums · 2 Notebooks · 3 Prose notes · 4 Leaf projects · 5 Root notes"
                + " · 6 Projects · 7 Areas"
        )
        XCTAssertEqual(
            presentation.legendAccessibilityLabel,
            "Route scopes: 1 Albums; 2 Notebooks; 3 Prose notes; 4 Leaf projects, current;"
                + " 5 Root notes; 6 Projects; 7 Areas"
        )
        XCTAssertNil(presentation.broaderHint)
        XCTAssertEqual(
            presentation.accessibilityLabel,
            "Leaf projects menu, Projects that report under another project, 6 results"
        )
        XCTAssertEqual(
            try self.presentation("home-scope-complete-area-bare.json").legend
                .filter(\.isActive).map(\.label),
            ["Areas"]
        )
    }

    func testEmptyStatesNameTheBroaderDigit() throws {
        let leaf = try presentation("home-scope-complete-leaf-empty.json")
        XCTAssertTrue(leaf.isEmpty)
        XCTAssertEqual(leaf.emptyStateText, "No leaf projects match “xyz”")
        XCTAssertEqual(leaf.broaderHint, "Try @6 for Projects")
        XCTAssertEqual(
            leaf.accessibilityLabel,
            "Leaf projects menu, Projects that report under another project,"
                + " No leaf projects match “xyz”, Try @6 for Projects"
        )
        XCTAssertEqual(leaf.legend.count, 7)

        let area = try presentation("home-scope-complete-area-empty.json")
        XCTAssertEqual(area.emptyStateText, "No areas match “xyz”")
        XCTAssertEqual(area.broaderHint, "Try @5 for Root notes")

        let root = try presentation("home-scope-complete-root-empty.json")
        XCTAssertEqual(root.emptyStateText, "No root notes match “xyz”")
        XCTAssertNil(root.broaderHint)

        let partial = try presentation("home-scope-complete-leaf-empty-partial.json")
        XCTAssertEqual(partial.emptyStateText, "No leaf projects match “xyz”")
        XCTAssertNil(partial.broaderHint)
        XCTAssertEqual(partial.legendText, "4 Leaf projects · 5 Root notes")
    }

    func testOlderBobHeaderPresentsExactlyAsBefore() throws {
        let albums = try presentation("route-scope-complete-album-bare.json")
        XCTAssertNil(albums.description)
        XCTAssertEqual(albums.legend, [])
        XCTAssertNil(albums.legendAccessibilityLabel)
        XCTAssertNil(albums.broaderHint)
        XCTAssertEqual(albums.accessibilityLabel, "Albums menu, 2 results")
        let empty = try presentation("route-scope-complete-album-empty.json")
        XCTAssertNil(empty.broaderHint)
        XCTAssertEqual(empty.accessibilityLabel, "Albums menu, No albums match “q”")

        // Scoped album, notebook, and prose rows keep their we.5/we.6 layout.
        for (fixture, query) in [
            ("route-scope-complete-album-bare.json", ""),
            ("route-scope-complete-notebook-py.json", "py"),
            ("route-scope-complete-prose-s.json", "s"),
        ] {
            let response = try completion(fixture)
            let candidate = try XCTUnwrap(response.candidates.first, fixture)
            let scoped = rowContent(candidate, in: response)
            let plain = completionRowContent(
                for: candidate, context: "route", query: query, routeScoped: true)
            XCTAssertEqual(scoped, plain, fixture)
            XCTAssertNil(scoped.roleBadge, fixture)
            XCTAssertFalse(scoped.primaryTruncatesMiddle, fixture)
            XCTAssertNil(scoped.detailLineLimit, fixture)
        }
    }

    func testTwoDigitsForOneKindKeepBothLegendEntriesButOnlyTheTypedOneIsActive() throws {
        let response = try decodeCompletionJSON(
            #"{"ok":true,"grammar":48,"cursor":2,"replacement":{"start":1,"end":2},"#
                + #""context":"route","query":"","candidates":[],"#
                + #""route_scope":{"key":"8","kind":"leaf","label":"Leaf projects","#
                + #""description":" ","legend":[{"key":"4","label":"Leaf projects"},"#
                + #"{"key":"8","label":"Leaf projects"},{"key":"9","label":" "}]}}"#
        )
        let presentation = try XCTUnwrap(CaptureRouteScopeMenuPresentation(response: response))
        XCTAssertEqual(presentation.legend.map(\.key), ["4", "8"])
        XCTAssertEqual(presentation.legend.map(\.isActive), [false, true])
        // A blank description shows no subtitle.
        XCTAssertNil(presentation.description)
        XCTAssertEqual(presentation.emptyStateText, "No leaf projects in this vault")
    }

    // MARK: - Row presentation

    func testLeafRowsShowBreadcrumbAndSummaryInPlaceOfTheFilename() throws {
        let response = try completion("home-scope-complete-leaf-bare.json")
        let monitor = try row("sase_monitor", in: response)
        XCTAssertEqual(monitor.primaryText, "sase_monitor")
        XCTAssertEqual(monitor.secondaryText, "dev › sase")
        XCTAssertEqual(monitor.detailText, "Watch long commands without blocking a turn")
        XCTAssertEqual(monitor.detailLineLimit, 1)
        XCTAssertEqual(monitor.badges, ["project", "wip"])
        // Every row of `Leaf projects` is a leaf; leaves never get a pill.
        XCTAssertNil(monitor.roleBadge)
        XCTAssertTrue(monitor.primaryTruncatesMiddle)
        XCTAssertEqual(monitor.symbolName, "signpost.right")
        XCTAssertEqual(
            monitor.accessibilityLabel,
            "Destination, sase_monitor, under dev, sase, project, wip, leaf role,"
                + " Watch long commands without blocking a turn"
        )

        let post = try row("sase_blog_post-2027", in: response)
        XCTAssertEqual(post.secondaryText, "dev › sase › sase_blog")
        // No summary: no detail line.
        let memory = try row("sase_memory", in: response)
        XCTAssertNil(memory.detailText)
        XCTAssertNil(memory.detailLineLimit)
        XCTAssertEqual(memory.secondaryText, "dev › sase")

        let long = try row("sase_agent_handoff_successor_launch_reliability", in: response)
        XCTAssertEqual(long.primaryText, "sase_agent_handoff_successor_launch_reliability")
        XCTAssertTrue(long.primaryTruncatesMiddle)
        XCTAssertEqual(long.detailLineLimit, 1)
    }

    func testProjectsScopeMarksOnlyRootProjectsWithARootPill() throws {
        let response = try completion("home-scope-complete-project-bare.json")
        for stem in ["bob", "job_2026", "sase", "sase_blog"] {
            let content = try row(stem, in: response)
            XCTAssertEqual(content.roleBadge, "root", stem)
            XCTAssertEqual(content.badges, ["project", "wip"], stem)
            XCTAssertTrue(content.accessibilityLabel.contains("root role"), stem)
        }
        for stem in ["bob_git", "job_email_recruiters", "sase_monitor", "sase_memory"] {
            XCTAssertNil(try row(stem, in: response).roleBadge, stem)
        }
        XCTAssertEqual(try row("sase_blog", in: response).secondaryText, "dev › sase")
        XCTAssertEqual(try row("sase", in: response).secondaryText, "dev")
        XCTAssertEqual(try row("sase", in: response).detailText, "Agent tooling")
    }

    func testRootNotesScopeNeverRestatesItsOwnRole() throws {
        let response = try completion("home-scope-complete-root-bare.json")
        for candidate in response.candidates {
            let content = rowContent(candidate, in: response)
            XCTAssertNil(content.roleBadge, candidate.route ?? "")
            XCTAssertEqual(candidate.role, "root", candidate.route ?? "")
        }
        // A top-level area has no breadcrumb, and its `cash.md` filename
        // only repeats the stem, so no location line shows.
        let cash = try row("cash", in: response)
        XCTAssertNil(cash.secondaryText)
        XCTAssertEqual(cash.badges, ["area"])
        XCTAssertEqual(cash.detailText, "Money in and out")
        XCTAssertEqual(
            cash.accessibilityLabel,
            "Destination, cash, area, root role, Money in and out"
        )
        let inbox = try row("mac_inbox", in: response)
        XCTAssertEqual(inbox.badges, ["inbox"])
        XCTAssertEqual(inbox.detailText, "Default capture target")
        XCTAssertNil(try row("job", in: response).detailText)
    }

    func testAreasScopeRowsCarryNoRole() throws {
        let response = try completion("home-scope-complete-area-bare.json")
        let dev = try row("dev", in: response)
        XCTAssertNil(dev.roleBadge)
        XCTAssertNil(dev.secondaryText)
        XCTAssertEqual(dev.detailText, "Software projects")
        XCTAssertEqual(dev.accessibilityLabel, "Destination, dev, area, Software projects")
    }

    func testAFilenameThatSaysMoreThanTheStemStays() throws {
        let response = try decodeCompletionJSON(
            #"{"ok":true,"grammar":48,"cursor":2,"replacement":{"start":1,"end":2},"#
                + #""context":"route","query":"","candidates":[{"replacement":"ops","#
                + #""route":"ops","label":"areas/ops.md","kind":"area"}],"#
                + #""route_scope":{"key":"7","kind":"area","label":"Areas"}}"#
        )
        XCTAssertEqual(try row("ops", in: response).secondaryText, "areas/ops.md")
    }

    func testUnscopedRouteRowsKeepTheFilenameLine() throws {
        // Bob's bare `@` menu carries no scope and no home detail.
        let response = try completion("home-scope-expand-complete-bare-route.json")
        XCTAssertNil(response.routeScope)
        let gitRow = try XCTUnwrap(response.candidates.first { $0.route == "bob_git" })
        let content = completionRowContent(for: gitRow, context: "route", query: "")
        XCTAssertEqual(content.primaryText, "bob_git")
        XCTAssertEqual(content.secondaryText, "bob_git.md")
        XCTAssertEqual(content.badges, ["project", "wip"])
        XCTAssertNil(content.roleBadge)
        XCTAssertNil(content.detailText)
        XCTAssertFalse(content.primaryTruncatesMiddle)
        XCTAssertEqual(content.accessibilityLabel, "Destination, bob_git, bob_git.md, project, wip")

        // A scoped home row rendered outside its scope keeps today's row.
        let leaves = try completion("home-scope-complete-leaf-bare.json")
        let monitor = try XCTUnwrap(leaves.candidates.first { $0.route == "sase_monitor" })
        let plain = completionRowContent(for: monitor, context: "route", query: "")
        XCTAssertEqual(plain.secondaryText, "sase_monitor.md")
        XCTAssertNil(plain.detailText)
        XCTAssertNil(plain.roleBadge)
    }

    func testHomeRowsEmphasizeTheSegmentMatchAndBobsAccelerator() throws {
        let menu = try completion("home-scope-complete-leaf-mon.json")
        let monitor = rowContent(menu.candidates[0], in: menu)
        XCTAssertEqual(menu.candidates[0].matchKind, "segment")
        XCTAssertEqual(monitor.primaryMatchRange, 5..<8)

        let expand = try completion("home-scope-expand-complete-leaf-bare.json")
        XCTAssertEqual(
            expand.candidates.map(\.accelerator),
            ["g", "j", "a", "p", "me", "mo"]
        )
        XCTAssertEqual(try row("sase_monitor", in: expand).acceleratorRange, 5..<7)
        XCTAssertEqual(try row("bob_git", in: expand).acceleratorRange, 4..<5)
        XCTAssertEqual(try row("sase_blog_post-2027", in: expand).acceleratorRange, 10..<11)
    }

    // MARK: - Expansion and overtype

    func testEveryHomeKindAbsorbsBobsOvertypeAndOpensNoMenu() throws {
        let cases: [(String, String, String, String, String, String)] = [
            // fixture, draft, kind, expanded, peeled, overtype
            (
                "home-scope-expand-complete-leaf-mon.json", "@4mon", "leaf",
                "@sase_monitor", "@4mo", "itor"
            ),
            (
                "home-scope-expand-complete-leaf-mo.json", "@4mo", "leaf",
                "@sase_monitor", "@4m", "nitor"
            ),
            (
                "home-scope-expand-complete-leaf-post.json", "@4post", "leaf",
                "@sase_blog_post-2027", "@4pos", "-2027"
            ),
            (
                "home-scope-expand-complete-leaf-job.json", "@4job", "leaf",
                "@job_email_recruiters", "@4jo", "_email_recruiters"
            ),
            ("home-scope-expand-complete-root-d.json", "@5d", "root", "@dev", "@5", "ev"),
            (
                "home-scope-expand-complete-project-g.json", "@6g", "project",
                "@bob_git", "@6", "it"
            ),
            ("home-scope-expand-complete-area-c.json", "@7c", "area", "@cash", "@7", "ash"),
        ]
        for (fixture, draft, kind, expanded, peeled, overtype) in cases {
            let response = try completion(fixture)
            let plan = try XCTUnwrap(
                CaptureTypeExpansionPlan.make(draft: draft, response: response), fixture)
            XCTAssertEqual(plan.routeScope?.kind, kind, fixture)
            XCTAssertEqual(plan.expandedDraft, expanded, fixture)
            XCTAssertEqual(plan.caretUTF16, (expanded as NSString).length, fixture)
            XCTAssertEqual(plan.peeledDraft, peeled, fixture)
            XCTAssertNil(plan.continuation, fixture)
            XCTAssertNil(plan.lead, fixture)
            XCTAssertEqual(plan.overtype, overtype, fixture)
            XCTAssertEqual(plan.absorbableOvertype, overtype, fixture)
        }
    }

    func testAmbiguousAndBareHomeMenusNeverPlan() throws {
        for (fixture, draft) in [
            ("home-scope-expand-complete-leaf-m.json", "@4m"),
            ("home-scope-expand-complete-leaf-bare.json", "@4"),
            ("home-scope-expand-complete-area-bare.json", "@7"),
            ("home-scope-complete-leaf-mon.json", "@4mon"),
        ] {
            XCTAssertNil(
                CaptureTypeExpansionPlan.make(draft: draft, response: try completion(fixture)),
                fixture
            )
        }
    }

    // MARK: - Helpers

    private static let fullLegend = [
        ("1", "Albums"), ("2", "Notebooks"), ("3", "Prose notes"), ("4", "Leaf projects"),
        ("5", "Root notes"), ("6", "Projects"), ("7", "Areas"),
    ].map { CaptureCompletionRouteScopeLegendEntry(key: $0.0, label: $0.1) }

    private func rowContent(
        _ candidate: CaptureCompletionCandidate,
        in response: CaptureCompletionResponse
    ) -> CompletionRowContent {
        let scope = CaptureRouteScopeMenuPresentation(response: response)
        return completionRowContent(
            for: candidate,
            context: response.context,
            query: scope?.query ?? "",
            routeScoped: scope != nil,
            routeScopeKind: scope?.kind
        )
    }

    private func row(
        _ route: String,
        in response: CaptureCompletionResponse,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> CompletionRowContent {
        let candidate = try XCTUnwrap(
            response.candidates.first { $0.route == route }, route, file: file, line: line)
        return rowContent(candidate, in: response)
    }

    private func presentation(_ name: String) throws -> CaptureRouteScopeMenuPresentation {
        try XCTUnwrap(CaptureRouteScopeMenuPresentation(response: try completion(name)), name)
    }

    private func fixtureText(_ name: String) throws -> String {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        return try String(contentsOf: fixtures.appendingPathComponent(name), encoding: .utf8)
    }

    private func completion(_ name: String) throws -> CaptureCompletionResponse {
        try JSONDecoder().decode(
            CaptureCompletionResponse.self,
            from: Data(try fixtureText(name).utf8)
        )
    }

    private func decodeCompletionJSON(_ json: String) throws -> CaptureCompletionResponse {
        try JSONDecoder().decode(CaptureCompletionResponse.self, from: Data(json.utf8))
    }
}
