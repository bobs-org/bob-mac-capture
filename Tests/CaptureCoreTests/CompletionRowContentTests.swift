import Foundation
import XCTest

@testable import CaptureCore

final class CompletionRowContentTests: XCTestCase {
    func testRequirementMarkerHasItsOwnSemanticCategory() {
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "req_marker"), .requirementMarker)
        XCTAssertEqual(
            captureSemanticCategory(
                forSpan: CaptureSpan(start: 2, end: 6, kind: "req_marker", depth: 1)),
            .requirementMarker
        )
    }

    func testMergeInSpansUseArrowAndRouteColorFamilies() {
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "merge_in_arrow"), .section)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "merge_in_source"), .route)
    }

    func testRecordFieldRowsSurfaceRequiredDefaultAndListBadges() throws {
        let response = try decodeCompletionFixture("record-complete-field.json")
        XCTAssertEqual(CaptureCompletionContext(rawContext: "record_field"), .recordField)
        let status = try XCTUnwrap(response.candidates.first { $0.key == "status" })
        let statusContent = completionRowContent(
            for: status,
            context: "record_field",
            query: ""
        )
        XCTAssertEqual(statusContent.category, .recordFieldKey)
        XCTAssertEqual(statusContent.contextLabel, "Record field")
        XCTAssertEqual(statusContent.primaryText, "Status")
        XCTAssertEqual(statusContent.badges, ["required"])
        XCTAssertEqual(
            statusContent.detailText,
            "Choose whether this place is a plan or one we enjoyed.")
        XCTAssertEqual(
            statusContent.accessibilityHint,
            "Inserts this field into the record draft. "
                + "Choose whether this place is a plan or one we enjoyed."
        )

        let companions = try XCTUnwrap(response.candidates.first { $0.key == "companions" })
        let companionContent = completionRowContent(
            for: companions,
            context: "record_field",
            query: ""
        )
        XCTAssertEqual(companionContent.badges, ["default", "list"])
    }

    func testRecordFieldRowsKeepCompactHintWhenUndescribed() throws {
        let response = try decodeCompletionFixture("record-complete-field.json")
        let visibility = try XCTUnwrap(response.candidates.first { $0.key == "visibility" })
        XCTAssertNil(visibility.description)
        let content = completionRowContent(
            for: visibility,
            context: "record_field",
            query: ""
        )
        XCTAssertNil(content.detailText)
        XCTAssertEqual(content.accessibilityHint, "Inserts this field into the record draft.")
    }

    func testRecordValueRowsUseDisplayText() throws {
        let response = try decodeCompletionFixture("record-complete-next-missing-first.json")
        XCTAssertEqual(CaptureCompletionContext(rawContext: "record_value"), .recordValue)
        let liked = try XCTUnwrap(response.candidates.first { $0.recordValue == "liked" })
        let content = completionRowContent(for: liked, context: "record_value", query: "")
        XCTAssertEqual(content.category, .recordFieldValue)
        XCTAssertEqual(content.contextLabel, "Record value")
        XCTAssertEqual(content.primaryText, "Liked")
        XCTAssertEqual(
            content.accessibilityHint,
            "Sets this field value. A place we visited and would recommend returning to.")
    }

    func testRecordValueRowsSurfaceOutlineBreadcrumbAsSecondaryText() {
        let nested = CaptureCompletionCandidate(
            replacement: "macros",
            detail: "in 🧱 What is SASE?",
            display: "📜 Macros",
            recordValue: "macros"
        )
        let nestedContent = completionRowContent(
            for: nested,
            context: "record_value",
            query: ""
        )
        XCTAssertEqual(nestedContent.primaryText, "📜 Macros")
        XCTAssertEqual(nestedContent.secondaryText, "in 🧱 What is SASE?")

        let root = CaptureCompletionCandidate(
            replacement: "what",
            display: "🧱 What is SASE?",
            recordValue: "what"
        )
        let rootContent = completionRowContent(
            for: root,
            context: "record_value",
            query: ""
        )
        XCTAssertEqual(rootContent.primaryText, "🧱 What is SASE?")
        XCTAssertNil(rootContent.secondaryText)
    }

    func testRecordValueFallbackKeepsBreadcrumbAndAddsDescriptionLine() {
        let candidate = CaptureCompletionCandidate(
            replacement: "glossary",
            detail: "in 🧱 What is SASE? › 🧠 Memory",
            label: "📚 Glossary",
            description: "Terms and definitions maintained as a memory web.",
            display: "📚 Glossary",
            recordValue: "glossary"
        )

        let content = completionRowContent(for: candidate, context: "record_value", query: "glo")

        XCTAssertEqual(content.primaryText, "📚 Glossary")
        XCTAssertEqual(content.secondaryText, "in 🧱 What is SASE? › 🧠 Memory")
        XCTAssertEqual(content.detailText, "Terms and definitions maintained as a memory web.")
        XCTAssertEqual(
            content.accessibilityHint,
            "Sets this field value. Terms and definitions maintained as a memory web."
        )
    }

    func testRecordTargetRowsShowTitleStatusAndRoute() throws {
        let response = try decodeCompletionFixture("record-complete-target-create.json")
        XCTAssertEqual(CaptureCompletionContext(rawContext: "record_target"), .recordTarget)
        let burger = try XCTUnwrap(
            response.candidates.first { $0.title == "Burger Joint" }
        )
        let content = completionRowContent(for: burger, context: "record_target", query: "")
        XCTAssertEqual(content.category, .recordRoute)
        XCTAssertEqual(content.contextLabel, "Existing record")
        XCTAssertEqual(content.primaryText, "Burger Joint")
        XCTAssertEqual(content.secondaryText, "Liked · Burgers · Clark")
        XCTAssertEqual(content.badges, ["@eat/burger_joint"])
        XCTAssertEqual(content.accessibilityHint, "Updates this existing record.")
    }

    func testRecordSpansMapToRecordSemanticCategoriesAndUnknownStaysNeutral() {
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "record_route"), .recordRoute)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "record_stem"), .recordStem)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "record_field_key"), .recordFieldKey)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "record_field_value"), .recordFieldValue)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "record_ref"), .recordRef)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "record_section"), .section)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "record_future_kind"), .neutral)
        XCTAssertEqual(
            captureSemanticCategory(forSpan: CaptureSpan(start: 0, end: 5, kind: "record_route")),
            .recordRoute
        )
    }

    func testRecordRefRowsUseAlbumGroupAndStemBadge() throws {
        let response = try decodeCompletionFixture("record-complete-record-ref.json")
        XCTAssertEqual(CaptureCompletionContext(rawContext: "record_ref"), .recordRef)
        XCTAssertEqual(response.initialSelection, "none")
        XCTAssertTrue(response.opensWithoutSelection)
        XCTAssertNil(response.picker)
        XCTAssertNil(response.autoApply)
        let candidate = try XCTUnwrap(response.candidates.first { $0.stem == "ninja_sushi" })
        XCTAssertEqual(candidate.recordGroup?.key, "liked")
        XCTAssertEqual(candidate.recordGroup?.label, "Liked")
        XCTAssertEqual(candidate.group, "Liked")
        XCTAssertEqual(candidate.groupKey, "liked")
        let content = completionRowContent(for: candidate, context: "record_ref", query: "")
        XCTAssertEqual(content.category, .recordRef)
        XCTAssertEqual(content.contextLabel, "Liked")
        XCTAssertEqual(content.primaryText, "Ninja Sushi")
        XCTAssertEqual(content.badges, ["+ninja_sushi"])
        XCTAssertTrue(content.accessibilityLabel.hasPrefix("Link record Ninja Sushi"))
        XCTAssertEqual(content.accessibilityHint, "Link record Ninja Sushi.")
    }

    func testNewRecordRefResponseFallsBackToGenericRowsForPreDedicatedMac() throws {
        // Before e65a72d the client doesn't know this context. It must still
        // decode and show the Bob row through the neutral generic fallback.
        let response = try decodeCompletionFixture("record-complete-record-ref-exact.json")
        let candidate = try XCTUnwrap(response.candidates.first)
        let content = completionRowContent(for: candidate, context: "record_ref_v48", query: "")
        XCTAssertEqual(content.category, .neutral)
        XCTAssertEqual(content.primaryText, "Ninja Sushi")
    }

    func testPreE65a72dStringGroupDecoderReadsNewBobRecordContexts() throws {
        struct PreE65a72dCandidate: Decodable {
            let replacement: String
            let title: String?
            let group: String?
            let kind: String?

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                replacement = try container.decode(String.self, forKey: .replacement)
                title = try container.decodeIfPresent(String.self, forKey: .title)
                group = try container.decodeIfPresent(String.self, forKey: .group)
                kind = try container.decodeIfPresent(String.self, forKey: .kind)
            }

            private enum CodingKeys: String, CodingKey {
                case replacement, title, group, kind
            }
        }
        struct PreE65a72dResponse: Decodable {
            let context: String
            let candidates: [PreE65a72dCandidate]
        }
        func decode(_ name: String) throws -> PreE65a72dResponse {
            let fixtures = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures", isDirectory: true)
            let data = try Data(contentsOf: fixtures.appendingPathComponent(name))
            return try JSONDecoder().decode(PreE65a72dResponse.self, from: data)
        }

        let recordRef = try decode("record-complete-record-ref-exact.json")
        XCTAssertEqual(recordRef.context, "record_ref")
        XCTAssertEqual(recordRef.candidates.first?.group, "Liked")
        XCTAssertEqual(recordRef.candidates.first?.title, "Ninja Sushi")
        XCTAssertEqual(recordRef.candidates.first?.replacement, "+ninja_sushi")

        let tag = try decode("record-complete-record-tag.json")
        XCTAssertEqual(tag.context, "record_tag")
        XCTAssertEqual(tag.candidates.first?.title, "Hidden note")
        XCTAssertEqual(tag.candidates.first?.replacement, "#hide")

        let section = try decode("record-complete-record-section.json")
        XCTAssertEqual(section.context, "record_section")
        XCTAssertEqual(section.candidates.first?.title, "Evidence")
        XCTAssertFalse(section.candidates.isEmpty)
    }

    func testRecordTagRowIsAHideUtility() throws {
        let response = try decodeCompletionFixture("record-complete-record-tag.json")
        XCTAssertEqual(CaptureCompletionContext(rawContext: "record_tag"), .recordTag)
        XCTAssertNil(response.picker)
        let hide = try XCTUnwrap(response.candidates.first)
        let content = completionRowContent(for: hide, context: "record_tag", query: "hi")
        XCTAssertEqual(content.category, .directive)
        XCTAssertEqual(content.contextLabel, "Record tag")
        XCTAssertEqual(content.primaryText, "Hidden note")
        XCTAssertEqual(content.accessibilityHint, "Hides this note and its nested bullets.")
    }

    func testRecordSectionRowsReuseNotebookSectionSurface() throws {
        let response = try decodeCompletionFixture("record-complete-record-section.json")
        XCTAssertEqual(CaptureCompletionContext(rawContext: "record_section"), .recordSection)
        XCTAssertNil(response.picker)
        let evidence = try XCTUnwrap(response.candidates.first { $0.title == "Evidence" })
        let existing = completionRowContent(for: evidence, context: "record_section", query: "Evi")
        XCTAssertEqual(existing.category, .section)
        XCTAssertEqual(existing.contextLabel, "Record section")
        XCTAssertEqual(existing.primaryText, "Evidence")

        let created = try XCTUnwrap(response.candidates.first { $0.creates })
        let newContent = completionRowContent(for: created, context: "record_section", query: "Evi")
        XCTAssertEqual(newContent.category, .priority)
        XCTAssertEqual(newContent.badges, ["New section"])

        let hideResponse = try decodeCompletionFixture("record-complete-record-section-hide.json")
        let hide = try XCTUnwrap(hideResponse.candidates.first)
        let hideContent = completionRowContent(for: hide, context: "record_section", query: "hi")
        XCTAssertEqual(hideContent.category, .directive)
        XCTAssertEqual(hideContent.contextLabel, "Record tag")
        XCTAssertEqual(hideContent.primaryText, "#hide")
        XCTAssertEqual(hideContent.accessibilityHint, "Hides this note and its nested bullets.")
    }

    func testRouteContextPrefersRouteAsPrimaryAndSurfacesLabelKindStatusAsSecondaryBadges() {
        let candidate = CaptureCompletionCandidate(
            replacement: "today",
            route: "today",
            label: "today.md",
            kind: "inbox",
            status: "active"
        )

        let content = completionRowContent(for: candidate, context: "route", query: "tod")

        XCTAssertEqual(content.category, .route)
        XCTAssertEqual(content.contextLabel, "Destination")
        XCTAssertEqual(content.primaryText, "today")
        XCTAssertEqual(content.secondaryText, "today.md")
        XCTAssertEqual(content.badges, ["inbox", "active"])
        XCTAssertEqual(content.primaryMatchRange, 0..<3)
        XCTAssertEqual(content.accessibilityLabel, "Destination, today, today.md, inbox, active")
    }

    func testRouteContextOmitsSecondaryWhenLabelMatchesPrimary() {
        let candidate = CaptureCompletionCandidate(
            replacement: "today",
            route: "today",
            label: "today",
            kind: "inbox"
        )

        let content = completionRowContent(for: candidate, context: "route", query: "")

        XCTAssertNil(content.secondaryText)
        XCTAssertNil(content.primaryMatchRange)
    }

    func testNotebookSectionBulletFallbackKeepsSectionAndCreateSemantics() {
        XCTAssertEqual(
            CaptureCompletionContext(rawContext: "notebook_section_bullet"),
            .notebookSectionBullet
        )
        let existing = completionRowContent(
            for: CaptureCompletionCandidate(
                replacement: "Setup\n  - ",
                title: "Setup",
                group: "notebook",
                consequence: "Adds to ## Setup"
            ),
            context: "notebook_section_bullet",
            query: "set"
        )
        XCTAssertEqual(existing.category, .section)
        XCTAssertEqual(existing.symbolName, "list.bullet.indent")
        XCTAssertEqual(existing.primaryText, "Setup")
        XCTAssertEqual(existing.primaryMatchRange, 0..<3)

        let create = completionRowContent(
            for: CaptureCompletionCandidate(
                replacement: "Wireguard\n  - ",
                detail: "did you mean WireGuard?",
                kind: "notebook_section_create",
                title: "Wireguard",
                group: "new",
                creates: true
            ),
            context: "notebook_section_bullet",
            query: "wire"
        )
        XCTAssertEqual(create.category, .priority)
        XCTAssertEqual(create.symbolName, "plus.square.dashed")
        XCTAssertEqual(create.badges, ["did you mean WireGuard?"])
        XCTAssertEqual(create.primaryMatchRange, nil)
    }

    func testRouteRecordRowsWithAlbumShowTitleOwnerAndSummary() {
        let candidate = CaptureCompletionCandidate(
            replacement: "eat/ ",
            summary: "Restaurants we have tried or want to try.",
            route: "eat/",
            label: "🍽️ New restaurant · 8",
            kind: "record",
            title: "Restaurants",
            owner: "body",
            breadcrumb: ["body", "Restaurants"]
        )

        let content = completionRowContent(for: candidate, context: "route", query: "eat")

        XCTAssertEqual(content.category, .route)
        XCTAssertEqual(content.contextLabel, "Destination")
        XCTAssertEqual(content.primaryText, "🍽️ New restaurant · 8")
        XCTAssertEqual(content.secondaryText, "Restaurants · body")
        XCTAssertEqual(content.detailText, "Restaurants we have tried or want to try.")
        XCTAssertEqual(content.badges, ["record"])
        XCTAssertEqual(content.accessibilityHint, "Sets the capture destination.")
        XCTAssertEqual(
            content.accessibilityLabel,
            "Destination, 🍽️ New restaurant · 8, Restaurants · body, record")
    }

    func testRouteRecordRowsWithoutAlbumKeepLegacyLayout() {
        let candidate = CaptureCompletionCandidate(
            replacement: "eat/ ",
            route: "eat/",
            label: "🍽️ New restaurant · 8",
            kind: "record"
        )

        let content = completionRowContent(for: candidate, context: "route", query: "")

        XCTAssertEqual(content.primaryText, "eat/")
        XCTAssertEqual(content.secondaryText, "🍽️ New restaurant · 8")
        XCTAssertNil(content.detailText)
        XCTAssertEqual(content.badges, ["record"])
    }

    func testPastSegmentRowsKeepBobsSuffixAndResolvedTimelineDetails() {
        let pomodoro = CaptureCompletionCandidate(
            replacement: "~1",
            label: "BUILD",
            kind: "pomodoro",
            name: "BUILD",
            start: "0830",
            end: "0900",
            minutes: 30,
            needsRepair: true
        )

        let pomodoroContent = completionRowContent(
            for: pomodoro,
            context: "pomodoro_past_segment",
            query: "1"
        )
        XCTAssertEqual(
            CaptureCompletionContext(rawContext: "pomodoro_past_segment"),
            .pomodoroPastSegment
        )
        XCTAssertEqual(pomodoroContent.category, .pomodoroStart)
        XCTAssertEqual(pomodoroContent.primaryText, "~1")
        XCTAssertEqual(pomodoroContent.primaryMatchRange, 1..<2)
        XCTAssertEqual(pomodoroContent.secondaryText, "BUILD · 0830–0900 · 30m")
        XCTAssertEqual(pomodoroContent.badges, ["needs !"])
        XCTAssertEqual(pomodoroContent.pastSegmentKind, "pomodoro")
        XCTAssertEqual(pomodoroContent.accessibilityHint, "Inserts Bob's segment suffix ~1.")

        let gap = CaptureCompletionCandidate(
            replacement: "~2+",
            label: "gap",
            kind: "gap",
            start: "0800",
            end: "0830",
            minutes: 30
        )
        let gapContent = completionRowContent(
            for: gap,
            context: "pomodoro_past_segment",
            query: "2+"
        )
        XCTAssertEqual(gapContent.category, .pomodoroPastSegment)
        XCTAssertEqual(gapContent.primaryText, "~2+")
        XCTAssertEqual(gapContent.secondaryText, "gap · 0800–0830 · 30m")
        XCTAssertEqual(gapContent.badges, ["gap"])
        XCTAssertEqual(gapContent.pastSegmentKind, "gap")
    }

    func testDirectiveRowShowsTokenNameSummaryDetailAndDisabledReason() {
        let candidate = CaptureCompletionCandidate(
            replacement: "",
            token: "%l",
            summary: "Queue this URL with companion audio",
            detail: "No `highlights.listen_command` is configured.",
            name: "Listen",
            disabledReason: "Configure `highlights.listen_command` to enable companion audio."
        )

        let content = completionRowContent(for: candidate, context: "directive", query: "")

        XCTAssertEqual(content.category, .directive)
        XCTAssertEqual(content.symbolName, "percent")
        XCTAssertEqual(content.contextLabel, CaptureCompletionMenu.directiveTitle)
        XCTAssertEqual(content.primaryText, "%l  Listen")
        XCTAssertEqual(content.secondaryText, "Queue this URL with companion audio")
        XCTAssertEqual(content.detailText, "No `highlights.listen_command` is configured.")
        XCTAssertEqual(
            content.badges,
            ["Configure `highlights.listen_command` to enable companion audio."]
        )
        XCTAssertTrue(content.isDisabled)
    }

    func testDirectiveRowTintsFromAdditiveKindAndFallsBackWithoutOne() {
        let missingKind = CaptureCompletionCandidate(
            replacement: "%c",
            token: "%c",
            summary: "Paste clipboard content",
            name: "Clip"
        )
        XCTAssertEqual(
            completionRowContent(for: missingKind, context: "directive", query: "").category,
            .directive
        )

        let fresh = CaptureCompletionCandidate(
            replacement: "%f",
            token: "%f",
            summary: "Fresh Next with today's stamp",
            kind: "fresh",
            name: "Fresh Next"
        )
        XCTAssertEqual(
            completionRowContent(for: fresh, context: "directive", query: "").category,
            .fresh
        )

        let schedule = CaptureCompletionCandidate(
            replacement: "%s4",
            token: "%s4",
            summary: "Schedule in four days",
            kind: "schedule",
            name: "Schedule"
        )
        XCTAssertEqual(
            completionRowContent(for: schedule, context: "directive", query: "").category,
            .schedule
        )

        let unknown = CaptureCompletionCandidate(
            replacement: "%x",
            token: "%x",
            kind: "future_kind",
            name: "Future"
        )
        XCTAssertEqual(
            completionRowContent(for: unknown, context: "directive", query: "").category,
            .neutral
        )
    }

    func testSnoozeContextRowsUseScheduleTintAndLabel() {
        let candidate = CaptureCompletionCandidate(
            replacement: "%z1245",
            label: "12:45 · after Running interview"
        )
        let content = completionRowContent(for: candidate, context: "snooze", query: "")
        XCTAssertEqual(content.category, .schedule)
        XCTAssertEqual(content.contextLabel, "Snooze")
        XCTAssertEqual(content.primaryText, "12:45 · after Running interview")
        XCTAssertEqual(content.secondaryText, "%z1245")
        XCTAssertEqual(content.symbolName, "clock")
    }

    func testEnabledDirectiveRowOmitsDisabledStyling() {
        let candidate = CaptureCompletionCandidate(
            replacement: "%c",
            token: "%c",
            summary: "Paste clipboard content",
            detail: "Add a count, such as `%c3`, to paste the last three clips.",
            cursorAfter: 11,
            name: "Clip"
        )

        let content = completionRowContent(for: candidate, context: "directive", query: "")

        XCTAssertEqual(content.primaryText, "%c  Clip")
        XCTAssertEqual(content.secondaryText, "Paste clipboard content")
        XCTAssertEqual(
            content.detailText,
            "Add a count, such as `%c3`, to paste the last three clips."
        )
        XCTAssertEqual(content.badges, [])
        XCTAssertFalse(content.isDisabled)
    }

    func testDirectiveAndTemplateSlotSpansMapToSemanticCategories() {
        XCTAssertEqual(
            captureSemanticCategory(
                forSpan: CaptureSpan(
                    start: 0,
                    end: 2,
                    kind: "directive",
                    directive: "template"
                )
            ),
            .directive
        )
        XCTAssertEqual(
            captureSemanticCategory(
                forSpan: CaptureSpan(start: 12, end: 15, kind: "template_placeholder", field: 2)
            ),
            .templateSlot(2)
        )
        XCTAssertEqual(
            captureSemanticCategory(
                forSpan: CaptureSpan(start: 20, end: 24, kind: "template_field", field: 2)
            ),
            .templateSlot(2)
        )
        XCTAssertEqual(
            captureSemanticCategory(forSpan: CaptureSpan(start: 0, end: 2, kind: "template_field")),
            .neutral
        )
    }

    func testRouteContextShowsTheMatchedAliasBesideTheCanonicalRoute() {
        let candidate = CaptureCompletionCandidate(
            replacement: "bob",
            route: "bob",
            label: "bob.md",
            kind: "project",
            alias: "bob-cli"
        )

        let content = completionRowContent(for: candidate, context: "route", query: "bob-cli")

        XCTAssertEqual(content.primaryText, "bob · aka bob-cli")
        XCTAssertEqual(content.secondaryText, "bob.md")
    }

    func testSectionContextShowsTitleAndHeadingLevelBadge() {
        let candidate = CaptureCompletionCandidate(
            replacement: "Design",
            title: "Design",
            level: 2
        )

        let content = completionRowContent(for: candidate, context: "section", query: "des")

        XCTAssertEqual(content.category, .section)
        XCTAssertEqual(content.contextLabel, "Section")
        XCTAssertEqual(content.primaryText, "Design")
        XCTAssertEqual(content.badges, ["H2"])
        XCTAssertEqual(content.primaryMatchRange, 0..<3)
    }

    func testDrawerContextShowsTitleAndBobDetailNotASwiftCount() {
        let candidate = CaptureCompletionCandidate(
            replacement: "requirements",
            detail: "3 notes",
            title: "REQUIREMENTS",
            blockID: "bar",
            text: "Parent task",
            group: "task",
            entryCount: 3,
            consequence: "Adds after \"fast disk\" in REQUIREMENTS"
        )

        let content = completionRowContent(for: candidate, context: "drawer", query: "req")

        XCTAssertEqual(content.category, .section)
        XCTAssertEqual(content.symbolName, "tray.full")
        XCTAssertEqual(content.contextLabel, "Drawer")
        XCTAssertEqual(content.primaryText, "REQUIREMENTS")
        XCTAssertEqual(content.secondaryText, "3 notes")
        XCTAssertEqual(content.badges, [])
        XCTAssertEqual(content.primaryMatchRange, 0..<3)
        XCTAssertEqual(
            content.accessibilityHint,
            "Adds after \"fast disk\" in REQUIREMENTS"
        )
        XCTAssertFalse(content.isDisabled)
    }

    func testDrawerContextWithoutDetailShowsNoCountAtAll() {
        let candidate = CaptureCompletionCandidate(
            replacement: "requirements",
            title: "REQUIREMENTS",
            blockID: "bar",
            text: "Parent task",
            entryCount: 0
        )

        let content = completionRowContent(for: candidate, context: "drawer", query: "")

        XCTAssertNil(content.secondaryText)
        XCTAssertEqual(content.badges, [])
        XCTAssertNil(content.primaryMatchRange)
        XCTAssertEqual(content.accessibilityHint, "Files the capture in this drawer.")
    }

    func testDrawerContextMarksNewAndRefusedRows() {
        let create = CaptureCompletionCandidate(
            replacement: "#perf-budget",
            title: "PERF BUDGET",
            group: "new",
            creates: true
        )
        let refused = CaptureCompletionCandidate(
            replacement: "#tasks",
            title: "TASKS",
            group: "new",
            refused: "TASKS is reserved",
            creates: true
        )

        let createContent = completionRowContent(for: create, context: "drawer", query: "perf")
        let refusedContent = completionRowContent(for: refused, context: "drawer", query: "tasks")

        XCTAssertEqual(createContent.symbolName, "plus.square.dashed")
        XCTAssertEqual(createContent.badges, ["New"])
        XCTAssertFalse(createContent.isDisabled)
        XCTAssertEqual(refusedContent.secondaryText, "TASKS is reserved")
        XCTAssertTrue(refusedContent.isDisabled)
    }

    func testTaskContextShowsTextSectionStatusAndBlockBadges() {
        let candidate = CaptureCompletionCandidate(
            replacement: "goog-exit",
            blockID: "goog-exit",
            statusSymbol: "x",
            statusName: "Done",
            text: "Ship the release",
            section: "Work"
        )

        let content = completionRowContent(for: candidate, context: "task", query: "")

        XCTAssertEqual(content.category, .blockID)
        XCTAssertEqual(content.symbolName, "link")
        XCTAssertEqual(content.contextLabel, "Parent Task")
        XCTAssertEqual(content.primaryText, "Ship the release")
        XCTAssertEqual(content.secondaryText, "Work")
        XCTAssertEqual(content.badges, ["[x] Done", "^goog-exit"])
    }

    func testTaskContextMissingBlockIDUsesAddIDPresentation() {
        let candidate = CaptureCompletionCandidate(
            replacement: "",
            route: "cash",
            taskRef: "8:missing",
            blockID: nil,
            requiresBlockID: true,
            statusSymbol: " ",
            statusName: "Todo",
            statusType: "TODO",
            text: "Plan the handoff",
            section: "Tasks"
        )

        let content = completionRowContent(for: candidate, context: "task", query: "hand")

        XCTAssertEqual(content.category, .priority)
        XCTAssertEqual(content.symbolName, "link.badge.plus")
        XCTAssertEqual(content.contextLabel, "Parent Task")
        XCTAssertEqual(content.primaryText, "Plan the handoff")
        XCTAssertEqual(content.badges, ["[ ] Todo", "Add ID"])
        XCTAssertEqual(content.primaryMatchRange, 9..<13)
        XCTAssertEqual(content.accessibilityHint, "Adds a block ID, then selects this task.")
    }

    func testTaskParentContextShowsParentTaskLabel() {
        let candidate = CaptureCompletionCandidate(
            replacement: "@sase+deep-fix",
            route: "sase",
            blockID: "deep-fix",
            statusSymbol: "*",
            statusName: "Next",
            text: "Fix deep bug",
            section: "Bugs"
        )

        let content = completionRowContent(for: candidate, context: "task_parent", query: "deep")

        XCTAssertEqual(content.category, .blockID)
        XCTAssertEqual(content.contextLabel, "Parent Task")
        XCTAssertEqual(content.primaryText, "Fix deep bug")
        XCTAssertEqual(content.secondaryText, "Bugs")
        XCTAssertEqual(content.badges, ["[*] Next", "^deep-fix"])
        XCTAssertEqual(content.primaryMatchRange, 4..<8)
    }

    func testRefTaskKindDrawsTheBookSymbolInEveryTaskPicker() {
        let contexts = [
            "active_task", "task_link", "task", "task_parent",
            "task_dependency", "task_complete",
        ]
        for context in contexts {
            let candidate = CaptureCompletionCandidate(
                replacement: "sase:ref-first-essay",
                route: "sase",
                blockID: "ref-first-essay",
                statusSymbol: "*",
                statusName: "Next",
                text: "First Essay",
                taskKind: "ref"
            )

            let content = completionRowContent(for: candidate, context: context, query: "")

            XCTAssertEqual(content.symbolName, "book", "context \(context)")
            XCTAssertEqual(content.primaryText, "First Essay", "context \(context)")
        }
    }

    func testRefTaskKindLeavesNonTaskPickersAlone() {
        let candidate = CaptureCompletionCandidate(
            replacement: "sase",
            route: "sase",
            label: "sase.md",
            kind: "project",
            taskKind: "ref"
        )

        let content = completionRowContent(for: candidate, context: "route", query: "")

        XCTAssertEqual(content.symbolName, "signpost.right")
    }

    func testOrdinaryTasksKeepTheirPickerSymbols() {
        let candidate = CaptureCompletionCandidate(
            replacement: "sase:deep-fix",
            route: "sase",
            blockID: "deep-fix",
            statusSymbol: "*",
            statusName: "Next",
            text: "Fix deep bug"
        )

        XCTAssertEqual(
            completionRowContent(for: candidate, context: "task", query: "").symbolName,
            "link"
        )
        XCTAssertEqual(
            completionRowContent(for: candidate, context: "active_task", query: "").symbolName,
            "bookmark"
        )
    }

    func testTaskKindDecodesAdditivelyFromBobJSON() throws {
        let candidate = try JSONDecoder().decode(
            CaptureCompletionCandidate.self,
            from: Data("""
            {"replacement":"sase:ref-x","route":"sase","block_id":"ref-x",
             "status_symbol":"*","status_name":"Next","text":"X",
             "task_kind":"ref"}
            """.utf8)
        )

        XCTAssertEqual(candidate.taskKind, "ref")
    }

    func testTaskKindDefaultsToNilForOlderBob() throws {
        let candidate = try JSONDecoder().decode(
            CaptureCompletionCandidate.self,
            from: Data("""
            {"replacement":"sase:deep-fix","text":"Fix deep bug"}
            """.utf8)
        )

        XCTAssertNil(candidate.taskKind)
    }

    func testPomodoroNameSelectableRowShowsNameTimeAndCurrentDuplicateBadges() {
        let candidate = CaptureCompletionCandidate(
            replacement: "memory",
            taskRef: "31:1a2b3c4d",
            statusSymbol: " ",
            childCount: 5,
            name: "MEMORY",
            requiresName: false,
            line: 31,
            state: "open",
            timeRange: "1205-1230",
            placeholder: false,
            isCurrent: true,
            matchCount: 2
        )

        let content = completionRowContent(for: candidate, context: "pomodoro_name", query: "mem")

        XCTAssertEqual(content.category, .section)
        XCTAssertEqual(content.symbolName, "timer")
        XCTAssertEqual(content.contextLabel, "Pomodoro")
        XCTAssertEqual(content.primaryText, "MEMORY")
        XCTAssertEqual(content.secondaryText, "1205-1230")
        XCTAssertEqual(content.badges, ["Current", "2 matches", "5 links"])
        XCTAssertEqual(content.primaryMatchRange, 0..<3)
        XCTAssertEqual(content.accessibilityHint, "Inserts this Pomodoro name.")
    }

    func testSplitAndMergeContextsPresentBobPomodoroCandidates() {
        let candidate = CaptureCompletionCandidate(
            replacement: "fix",
            childCount: 2,
            name: "FIX",
            themes: [CapturePomodoroThemeRef(key: "fix", name: "FIX")]
        )

        let splitType = completionRowContent(
            for: candidate,
            context: "pomodoro_split_type",
            query: "fi"
        )
        let mergeDestination = completionRowContent(
            for: candidate,
            context: "pomodoro_merge_dest",
            query: "fi"
        )

        XCTAssertEqual(splitType.contextLabel, "Split type")
        XCTAssertEqual(splitType.primaryText, "FIX")
        XCTAssertEqual(splitType.themeSwatches.count, 1)
        XCTAssertEqual(mergeDestination.contextLabel, "Merge")
        XCTAssertEqual(mergeDestination.primaryText, "FIX")
        XCTAssertEqual(mergeDestination.themeSwatches.count, 1)
    }

    func testPomodoroNameNameableRowUsesPriorityCategoryAndNameItBadge() {
        let candidate = CaptureCompletionCandidate(
            replacement: "",
            taskRef: "38:9f8e7d6c",
            statusSymbol: " ",
            childCount: 0,
            name: nil,
            requiresName: true,
            line: 38,
            state: "open",
            timeRange: nil,
            placeholder: true,
            isCurrent: false,
            matchCount: 1
        )

        let content = completionRowContent(for: candidate, context: "pomodoro_name", query: "")

        XCTAssertEqual(content.category, .priority)
        XCTAssertEqual(content.symbolName, "square.and.pencil")
        XCTAssertEqual(content.contextLabel, "Pomodoro")
        XCTAssertEqual(content.primaryText, "Unnamed Pomodoro")
        XCTAssertEqual(content.secondaryText, "Planned")
        XCTAssertEqual(content.badges, ["Empty", "Name it"])
        XCTAssertEqual(content.accessibilityHint, "Names this Pomodoro, then selects it.")
    }

    func testPomodoroNameUnnamedTimedRowUsesTimeRangeAsPrimary() {
        let candidate = CaptureCompletionCandidate(
            replacement: "",
            taskRef: "12:aaaabbbb",
            childCount: 3,
            name: nil,
            requiresName: true,
            timeRange: "0900-0930",
            placeholder: false,
            matchCount: 1
        )

        let content = completionRowContent(for: candidate, context: "pomodoro_name", query: "")

        XCTAssertEqual(content.primaryText, "0900-0930")
        XCTAssertNil(content.secondaryText)
        XCTAssertEqual(content.badges, ["3 links", "Name it"])
    }

    func testPomodoroNameCreationRowUsesTimerPlusAndCreateAffordance() {
        let candidate = CaptureCompletionCandidate(
            replacement: "future",
            childCount: 0,
            name: "FUTURE",
            requiresName: false,
            placeholder: true,
            createsPomodoro: true
        )

        let content = completionRowContent(for: candidate, context: "pomodoro_name", query: "fut")

        XCTAssertEqual(content.category, .priority)
        XCTAssertEqual(content.symbolName, "timer.badge.plus")
        XCTAssertEqual(content.contextLabel, "Pomodoro")
        XCTAssertEqual(content.primaryText, "FUTURE")
        XCTAssertEqual(content.secondaryText, "New future Pomodoro")
        XCTAssertEqual(content.badges, ["Create"])
        XCTAssertEqual(content.primaryMatchRange, 0..<3)
        XCTAssertEqual(content.accessibilityLabel, "Pomodoro, FUTURE, New future Pomodoro, Create")
        XCTAssertEqual(
            content.accessibilityHint,
            "Creates this named future Pomodoro when the draft is captured."
        )
    }

    func testUnconfiguredCreateRowAddsNotInYourTypesBadge() {
        let candidate = CaptureCompletionCandidate(
            replacement: "SNACK",
            name: "SNACK",
            createsPomodoro: true,
            themes: [
                CapturePomodoroThemeRef(
                    key: "snack",
                    name: "SNACK",
                    hueSource: "unconfigured",
                    configured: false
                ),
            ]
        )

        let content = completionRowContent(
            for: candidate,
            context: "pomodoro_name",
            query: "sna"
        )

        XCTAssertEqual(
            content.badges,
            ["Create", CaptureUnconfiguredThemePresentation.createBadge]
        )
        XCTAssertEqual(
            content.themeSwatches,
            [CaptureThemeSwatch(hue: nil, known: true, configured: false)]
        )
        XCTAssertTrue(content.accessibilityLabel.contains("not in your types"))
    }

    func testHistoryRowDoesNotAddUnconfiguredCreateBadge() {
        let candidate = CaptureCompletionCandidate(
            replacement: "SNACK",
            name: "SNACK",
            createsPomodoro: true,
            themes: [
                CapturePomodoroThemeRef(
                    key: "snack",
                    name: "SNACK",
                    hueSource: "unconfigured",
                    configured: false
                ),
            ],
            origin: "history"
        )

        let content = completionRowContent(
            for: candidate,
            context: "pomodoro_name",
            query: ""
        )

        XCTAssertFalse(
            content.badges.contains(CaptureUnconfiguredThemePresentation.createBadge)
        )
    }

    func testRecentPomodoroThemeShowsBobHueAndCanRenderHiddenUndoState() {
        let candidate = CaptureCompletionCandidate(
            replacement: "BOOKS",
            name: "BOOKS",
            createsPomodoro: true,
            themes: [
                CapturePomodoroThemeRef(
                    key: "books",
                    name: "BOOKS",
                    hue: .aqua,
                    hueSource: "pin"
                ),
            ],
            origin: "history",
            lastUsed: "2026-10-21",
            daysUsed: 3
        )

        let content = completionRowContent(
            for: candidate,
            context: "pomodoro_name",
            query: "boo",
            temporarilyHiddenThemeKey: "books"
        )

        XCTAssertEqual(content.primaryText, "BOOKS")
        XCTAssertEqual(content.secondaryText, "Hidden · ⌃D undo")
        XCTAssertEqual(content.themeSwatches, [CaptureThemeSwatch(hue: .aqua, known: true)])
        XCTAssertTrue(content.isHiddenThemeGhost)
        XCTAssertTrue(content.accessibilityHint.contains("Control+D"))

        let visible = completionRowContent(for: candidate, context: "pomodoro_name", query: "boo")
        XCTAssertEqual(visible.secondaryText, "Oct 21 · 3 days")
        XCTAssertTrue(visible.badges.contains("Pinned"))
        XCTAssertTrue(visible.accessibilityLabel.contains("BOOKS, aqua"))
        XCTAssertFalse(visible.isHiddenThemeGhost)
    }

    func testHistoryRowWithoutUsageReadsYourTypeNeverUsed() {
        let candidate = CaptureCompletionCandidate(
            replacement: "SNACK",
            name: "SNACK",
            createsPomodoro: true,
            themes: [
                CapturePomodoroThemeRef(
                    key: "snack",
                    name: "SNACK",
                    hueSource: "unconfigured",
                    configured: false
                ),
            ],
            origin: "history"
        )

        let content = completionRowContent(
            for: candidate, context: "pomodoro_name", query: "")
        XCTAssertEqual(content.secondaryText, "your type · never used")
    }

    func testHiddenGhostHintReadsTypeHiddenFromRecent() {
        let candidate = CaptureCompletionCandidate(
            replacement: "BOOKS",
            name: "BOOKS",
            createsPomodoro: true,
            themes: [
                CapturePomodoroThemeRef(
                    key: "books",
                    name: "BOOKS",
                    hue: .aqua,
                    hueSource: "pin"
                ),
            ],
            origin: "history"
        )

        let content = completionRowContent(
            for: candidate,
            context: "pomodoro_name",
            query: "boo",
            temporarilyHiddenThemeKey: "books"
        )
        XCTAssertTrue(
            content.accessibilityHint.contains("Type hidden from Recent"))
    }

    func testPomodoroNameNamedRowIgnoresAbsentCreatesPomodoro() {
        let candidate = CaptureCompletionCandidate(
            replacement: "memory",
            taskRef: "31:1a2b3c4d",
            childCount: 5,
            name: "MEMORY",
            requiresName: false,
            timeRange: "1205-1230",
            isCurrent: true,
            matchCount: 2,
            createsPomodoro: false
        )

        let content = completionRowContent(for: candidate, context: "pomodoro_name", query: "mem")

        XCTAssertEqual(content.symbolName, "timer")
        XCTAssertEqual(content.primaryText, "MEMORY")
        XCTAssertEqual(content.secondaryText, "1205-1230")
        XCTAssertEqual(content.badges, ["Current", "2 matches", "5 links"])
        XCTAssertEqual(content.accessibilityHint, "Inserts this Pomodoro name.")
    }

    func testPomodoroStartNameNextUpRowLeadsWithNextAndSingularLink() {
        let candidate = CaptureCompletionCandidate(
            replacement: "bugs",
            taskRef: "7:49ff9cb6",
            statusSymbol: " ",
            childCount: 1,
            name: "BUGS",
            requiresName: false,
            line: 7,
            state: "open",
            timeRange: nil,
            placeholder: true,
            isCurrent: false,
            matchCount: 1,
            createsPomodoro: false,
            nextUp: true
        )

        let content = completionRowContent(for: candidate, context: "pomodoro_start_name", query: "bu")

        XCTAssertEqual(content.category, .pomodoroStart)
        XCTAssertEqual(content.symbolName, "play.circle")
        XCTAssertEqual(content.contextLabel, "Start")
        XCTAssertEqual(content.primaryText, "BUGS")
        XCTAssertEqual(content.secondaryText, "Next up")
        XCTAssertEqual(content.badges, ["Next", "1 link"])
        XCTAssertEqual(content.primaryMatchRange, 0..<2)
        XCTAssertEqual(content.accessibilityHint, "Starts this Pomodoro now.")
    }

    func testPomodoroStartNameUnderlinesAcceleratorPrefix() {
        let candidate = CaptureCompletionCandidate(
            replacement: "build",
            name: "BUILD",
            accelerator: "b"
        )
        let content = completionRowContent(
            for: candidate, context: "pomodoro_start_name", query: "b")
        XCTAssertEqual(content.primaryText, "BUILD")
        XCTAssertEqual(content.primaryMatchRange, 0..<1)
        XCTAssertEqual(content.acceleratorRange, 0..<1)
        XCTAssertNil(
            completionRowContent(
                for: CaptureCompletionCandidate(replacement: "build", name: "BUILD"),
                context: "pomodoro_start_name",
                query: ""
            ).acceleratorRange
        )
    }

    func testPomodoroStartNamePlannedRowUsesPluralLinks() {
        let candidate = CaptureCompletionCandidate(
            replacement: "deep-work",
            taskRef: "9:a1781cce",
            statusSymbol: " ",
            childCount: 2,
            name: "DEEP WORK",
            requiresName: false,
            line: 9,
            state: "open",
            timeRange: nil,
            placeholder: true,
            isCurrent: false,
            matchCount: 1
        )

        let content = completionRowContent(for: candidate, context: "pomodoro_start_name", query: "")

        XCTAssertEqual(content.category, .pomodoroStart)
        XCTAssertEqual(content.symbolName, "play.circle")
        XCTAssertEqual(content.contextLabel, "Start")
        XCTAssertEqual(content.primaryText, "DEEP WORK")
        XCTAssertEqual(content.secondaryText, "Planned")
        XCTAssertEqual(content.badges, ["2 links"])
        XCTAssertNil(content.primaryMatchRange)
        XCTAssertEqual(content.accessibilityHint, "Starts this Pomodoro now.")
    }

    func testPomodoroStartNameNewRowCreatesAndStarts() {
        let candidate = CaptureCompletionCandidate(
            replacement: "rev",
            childCount: 0,
            name: "REV",
            requiresName: false,
            state: "open",
            timeRange: nil,
            placeholder: true,
            isCurrent: false,
            matchCount: 1,
            createsPomodoro: true
        )

        let content = completionRowContent(for: candidate, context: "pomodoro_start_name", query: "rev")

        XCTAssertEqual(content.category, .priority)
        XCTAssertEqual(content.symbolName, "timer.badge.plus")
        XCTAssertEqual(content.contextLabel, "Start")
        XCTAssertEqual(content.primaryText, "REV")
        XCTAssertEqual(content.secondaryText, "New session")
        XCTAssertEqual(content.badges, ["New"])
        XCTAssertEqual(content.primaryMatchRange, 0..<3)
        XCTAssertEqual(
            content.accessibilityHint,
            "Creates this Pomodoro and starts it now."
        )
    }

    func testPomodoroStartNameAgainRowNamesCompletedSessionWithEnDashRange() {
        let candidate = CaptureCompletionCandidate(
            replacement: "plan",
            taskRef: "5:fc7e2072",
            statusSymbol: "x",
            childCount: 1,
            name: "PLAN",
            requiresName: false,
            line: 5,
            state: "completed",
            timeRange: "0830-0855",
            placeholder: false,
            isCurrent: false,
            matchCount: 1,
            createsPomodoro: true
        )

        let content = completionRowContent(for: candidate, context: "pomodoro_start_name", query: "pl")

        XCTAssertEqual(content.category, .pomodoroStart)
        XCTAssertEqual(content.symbolName, "arrow.clockwise.circle")
        XCTAssertEqual(content.contextLabel, "Start")
        XCTAssertEqual(content.primaryText, "PLAN")
        XCTAssertEqual(content.secondaryText, "Last ran 0830–0855")
        XCTAssertEqual(content.badges, ["Again"])
        XCTAssertEqual(content.primaryMatchRange, 0..<2)
        XCTAssertEqual(content.accessibilityHint, "Starts a new PLAN session now.")
    }

    func testPomodoroStartNameItRowKeepsPriorityAndNameItBadge() {
        let candidate = CaptureCompletionCandidate(
            replacement: "",
            taskRef: "12:5c651ef9",
            statusSymbol: " ",
            childCount: 1,
            name: nil,
            requiresName: true,
            line: 12,
            state: "open",
            timeRange: nil,
            placeholder: true,
            isCurrent: false,
            matchCount: 1,
            nextUp: true
        )

        let content = completionRowContent(for: candidate, context: "pomodoro_start_name", query: "")

        XCTAssertEqual(content.category, .priority)
        XCTAssertEqual(content.symbolName, "square.and.pencil")
        XCTAssertEqual(content.contextLabel, "Start")
        XCTAssertEqual(content.primaryText, "Unnamed Pomodoro")
        XCTAssertEqual(content.secondaryText, "Next up")
        XCTAssertEqual(content.badges, ["1 link", "Name it"])
        XCTAssertEqual(content.accessibilityHint, "Names this Pomodoro, then selects it.")
    }

    func testPomodoroStartNameRunningRowTeachesOverrideRestart() {
        let candidate = CaptureCompletionCandidate(
            replacement: "bugs",
            taskRef: "7:63a70f13",
            statusSymbol: " ",
            childCount: 1,
            name: "BUGS",
            requiresName: false,
            line: 7,
            state: "open",
            timeRange: "0840-0905",
            placeholder: false,
            isCurrent: true,
            matchCount: 1
        )

        let content = completionRowContent(for: candidate, context: "pomodoro_start_name", query: "")

        XCTAssertEqual(content.category, .neutral)
        XCTAssertEqual(content.symbolName, "timer")
        XCTAssertEqual(content.contextLabel, "Start")
        XCTAssertEqual(content.primaryText, "BUGS")
        XCTAssertEqual(content.secondaryText, "Running 0840–0905")
        XCTAssertEqual(content.badges, ["Running"])
        XCTAssertEqual(
            content.accessibilityHint,
            "Already running. Restart it with =, or close it first with x."
        )
    }

    func testPomodoroStartNameRunningRowUnderKeepsOverrideTeachesSwap() {
        let candidate = CaptureCompletionCandidate(
            replacement: "capture",
            taskRef: "5:0acd7866",
            statusSymbol: " ",
            childCount: 2,
            name: "CAPTURE",
            requiresName: false,
            line: 5,
            state: "open",
            timeRange: "0920-0945",
            placeholder: false,
            isCurrent: true,
            matchCount: 1
        )
        let override = CaptureCompleteOverride(
            keepsLedger: true,
            running: CaptureCompleteOverrideRunning(
                pomodoroName: "CAPTURE",
                line: 5,
                timeRange: "0920-0945"
            )
        )

        let content = completionRowContent(
            for: candidate,
            context: "pomodoro_start_name",
            query: "",
            override: override
        )

        XCTAssertEqual(content.secondaryText, "Running 0920–0945")
        XCTAssertEqual(content.badges, ["Running"])
        XCTAssertEqual(
            content.accessibilityHint,
            "Already running — = restarts it; pick another Pomodoro to swap in"
        )
    }

    func testPomodoroStartNameRunningRowUnderFreshOverrideRestarts() {
        let candidate = CaptureCompletionCandidate(
            replacement: "capture",
            taskRef: "5:0acd7866",
            statusSymbol: " ",
            childCount: 2,
            name: "CAPTURE",
            requiresName: false,
            line: 5,
            state: "open",
            timeRange: "0920-0945",
            placeholder: false,
            isCurrent: true,
            matchCount: 1
        )
        let override = CaptureCompleteOverride(
            keepsLedger: false,
            running: CaptureCompleteOverrideRunning(
                pomodoroName: "CAPTURE",
                line: 5,
                timeRange: "0920-0945"
            )
        )

        let content = completionRowContent(
            for: candidate,
            context: "pomodoro_start_name",
            query: "",
            override: override
        )

        XCTAssertEqual(content.secondaryText, "Running 0920–0945")
        XCTAssertEqual(content.accessibilityHint, "Restarts it now")
    }

    func testPomodoroStartNameOpenRowUnderKeepsOverrideTakesOverLedger() {
        let candidate = CaptureCompletionCandidate(
            replacement: "bugs",
            taskRef: "9:49ff9cb6",
            statusSymbol: " ",
            childCount: 1,
            name: "BUGS",
            requiresName: false,
            line: 9,
            state: "open",
            timeRange: nil,
            placeholder: true,
            isCurrent: false,
            matchCount: 1,
            nextUp: true
        )
        let override = CaptureCompleteOverride(
            keepsLedger: true,
            running: CaptureCompleteOverrideRunning(
                pomodoroName: "CAPTURE",
                line: 5,
                timeRange: "0920-0945"
            )
        )

        let content = completionRowContent(
            for: candidate,
            context: "pomodoro_start_name",
            query: "bu",
            override: override
        )

        XCTAssertEqual(content.secondaryText, "Takes over 0920–0945")
        XCTAssertEqual(content.badges, ["Next", "1 link"])
        XCTAssertEqual(content.accessibilityHint, "Starts this Pomodoro now.")
    }

    func testPomodoroStartNameOpenRowUnderFreshOverrideKeepsDiscoveryText() {
        let candidate = CaptureCompletionCandidate(
            replacement: "sase",
            taskRef: "8:872a7840",
            statusSymbol: " ",
            childCount: 0,
            name: "SASE",
            requiresName: false,
            line: 8,
            state: "open",
            timeRange: nil,
            placeholder: true,
            isCurrent: false,
            matchCount: 1,
            nextUp: true
        )
        let override = CaptureCompleteOverride(
            keepsLedger: false,
            running: CaptureCompleteOverrideRunning(
                pomodoroName: "CAPTURE",
                line: 5,
                timeRange: "0920-0945"
            )
        )

        let content = completionRowContent(
            for: candidate,
            context: "pomodoro_start_name",
            query: "",
            override: override
        )

        XCTAssertEqual(content.secondaryText, "Next up")
        XCTAssertEqual(content.badges, ["Next", "Empty"])
    }

    func testPomodoroStartNameOpenRowWithoutRunningKeepsDiscoveryText() {
        let candidate = CaptureCompletionCandidate(
            replacement: "sase",
            taskRef: "3:872a7840",
            statusSymbol: " ",
            childCount: 0,
            name: "SASE",
            requiresName: false,
            line: 3,
            state: "open",
            timeRange: nil,
            placeholder: true,
            isCurrent: false,
            matchCount: 1,
            nextUp: true
        )
        let override = CaptureCompleteOverride(keepsLedger: true, running: nil)

        let content = completionRowContent(
            for: candidate,
            context: "pomodoro_start_name",
            query: "",
            override: override
        )

        XCTAssertEqual(content.secondaryText, "Next up")
        XCTAssertEqual(content.accessibilityHint, "Starts this Pomodoro now.")
    }

    func testPomodoroBlockIDContextUsesItsOwnLabel() {
        let candidate = CaptureCompletionCandidate(
            replacement: "goog-exit",
            blockID: "goog-exit",
            text: "Ship the release"
        )

        let content = completionRowContent(for: candidate, context: "pomodoro_block_id", query: "")

        XCTAssertEqual(content.contextLabel, "Pomodoro Task")
    }

    func testProjectTaskBlockIDContextUsesBlockIDLabel() {
        let candidate = CaptureCompletionCandidate(
            replacement: "draft-memo",
            blockID: "draft-memo",
            text: "Draft the memo"
        )

        let content = completionRowContent(
            for: candidate,
            context: "project_task_block_id",
            query: ""
        )

        XCTAssertEqual(content.category, .blockID)
        XCTAssertEqual(content.contextLabel, "Block ID")
    }

    func testActiveTaskQueuedNextRowShowsTaskTextRouteBlockAndPomodoroBadge() {
        let candidate = CaptureCompletionCandidate(
            replacement: "sase:deep-fix",
            route: "sase",
            blockID: "deep-fix",
            statusSymbol: "*",
            statusName: "Next",
            statusType: "ON_HOLD",
            text: "Fix deep bug",
            section: "Tasks",
            pomodoro: ActiveTaskPomodoro(line: 5, name: "BUGS", isCurrent: false)
        )

        let content = completionRowContent(for: candidate, context: "active_task", query: "dee")

        XCTAssertEqual(content.category, .blockID)
        XCTAssertEqual(content.symbolName, "bookmark")
        XCTAssertEqual(content.contextLabel, "Active Task")
        XCTAssertEqual(content.primaryText, "Fix deep bug")
        XCTAssertEqual(content.primaryMatchRange, 4..<7)
        XCTAssertEqual(content.secondaryText, "sase:deep-fix · Tasks")
        XCTAssertEqual(content.badges, ["BUGS"])
        XCTAssertEqual(
            content.accessibilityLabel,
            "Active Task, Fix deep bug, sase:deep-fix · Tasks, BUGS"
        )
        XCTAssertEqual(
            content.accessibilityHint,
            "Inserts this task's route and block ID."
        )
    }

    func testActiveTaskInProgressRowUsesDistinctGlyphAndTint() {
        let candidate = CaptureCompletionCandidate(
            replacement: "sase:outline",
            route: "sase",
            blockID: "outline",
            statusSymbol: "/",
            statusName: "In Progress",
            statusType: "IN_PROGRESS",
            text: "Outline talk",
            pomodoro: nil
        )

        let content = completionRowContent(for: candidate, context: "active_task", query: "")

        XCTAssertEqual(content.category, .schedule)
        XCTAssertEqual(content.symbolName, "play.circle")
        XCTAssertEqual(content.primaryText, "Outline talk")
        XCTAssertEqual(content.secondaryText, "sase:outline")
        XCTAssertEqual(content.badges, ["Not queued"])
        XCTAssertNil(content.primaryMatchRange)
    }

    func testActiveTaskCurrentPomodoroBadgeNamesNowAndTimeRange() {
        let candidate = CaptureCompletionCandidate(
            replacement: "sase:focus",
            route: "sase",
            blockID: "focus",
            statusSymbol: "/",
            statusName: "In Progress",
            statusType: "IN_PROGRESS",
            text: "Focus work",
            pomodoro: ActiveTaskPomodoro(
                line: 3,
                name: "CODING",
                timeRange: "0900-0930",
                isCurrent: true
            )
        )

        let content = completionRowContent(for: candidate, context: "active_task", query: "")

        XCTAssertEqual(content.badges, ["Now · CODING 0900-0930"])
    }

    func testActiveTaskUnnamedPlaceholderBadgeReadsPlanned() {
        let candidate = CaptureCompletionCandidate(
            replacement: "sase:focus",
            route: "sase",
            blockID: "focus",
            statusSymbol: "*",
            statusName: "Next",
            statusType: "ON_HOLD",
            text: "Focus work",
            pomodoro: ActiveTaskPomodoro(line: 8)
        )

        let content = completionRowContent(for: candidate, context: "active_task", query: "")

        XCTAssertEqual(content.category, .blockID)
        XCTAssertEqual(content.symbolName, "bookmark")
        XCTAssertEqual(content.badges, ["Planned"])
    }

    func testWikilinkNoteContextPrefersAliasAsPrimaryAndFlagsAliasBadge() {
        let candidate = CaptureCompletionCandidate(
            replacement: "Artificial Intelligence|AI]]",
            path: "Artificial Intelligence.md",
            name: "Artificial Intelligence",
            alias: "AI",
            matchKind: "exact_alias"
        )

        let content = completionRowContent(for: candidate, context: "wikilink_note", query: "AI")

        XCTAssertEqual(content.category, .wikilinkTarget)
        XCTAssertEqual(content.contextLabel, "Note")
        XCTAssertEqual(content.primaryText, "AI")
        XCTAssertEqual(content.secondaryText, "Artificial Intelligence.md")
        XCTAssertEqual(content.badges, ["Alias"])
        XCTAssertEqual(content.primaryMatchRange, 0..<2)
    }

    func testWikilinkNoteContextFallsBackToNameWithoutAlias() {
        let candidate = CaptureCompletionCandidate(
            replacement: "sase",
            path: "sase.md",
            name: "sase",
            matchKind: "exact_stem"
        )

        let content = completionRowContent(for: candidate, context: "wikilink_note", query: "sas")

        XCTAssertEqual(content.primaryText, "sase")
        XCTAssertTrue(content.badges.isEmpty)
        XCTAssertEqual(content.primaryMatchRange, 0..<3)
    }

    func testWikilinkHeadingContextShowsHeadingTextAndLevelBadge() {
        let candidate = CaptureCompletionCandidate(
            replacement: "Design]]",
            level: 3,
            path: "sase.md",
            name: "sase",
            heading: "Design"
        )

        let content = completionRowContent(for: candidate, context: "wikilink_heading", query: "des")

        XCTAssertEqual(content.category, .wikilinkHeading)
        XCTAssertEqual(content.contextLabel, "Heading")
        XCTAssertEqual(content.primaryText, "Design")
        XCTAssertEqual(content.secondaryText, "sase.md")
        XCTAssertEqual(content.badges, ["H3"])
    }

    func testWikilinkBlockContextShowsBlockIDAndPreviewBadge() {
        let candidate = CaptureCompletionCandidate(
            replacement: "goog-exit]]",
            blockID: "goog-exit",
            path: "sase.md",
            name: "sase",
            preview: "Paragraph"
        )

        let content = completionRowContent(for: candidate, context: "wikilink_block", query: "")

        XCTAssertEqual(content.category, .wikilinkBlock)
        XCTAssertEqual(content.contextLabel, "Block")
        XCTAssertEqual(content.primaryText, "^goog-exit")
        XCTAssertEqual(content.secondaryText, "sase.md")
        XCTAssertEqual(content.badges, ["Paragraph"])
    }

    func testUnknownContextFallsBackToNeutralCategoryAndReplacementText() {
        let candidate = CaptureCompletionCandidate(replacement: "fallback")

        let content = completionRowContent(for: candidate, context: nil, query: "")

        XCTAssertEqual(content.category, .neutral)
        XCTAssertEqual(content.symbolName, "text.cursor")
        XCTAssertEqual(content.contextLabel, "")
        XCTAssertEqual(content.primaryText, "fallback")
        XCTAssertEqual(content.accessibilityLabel, "fallback")
    }

    func testEmptyQueryProducesNoMatchRange() {
        let candidate = CaptureCompletionCandidate(replacement: "sase", path: "sase.md", name: "sase")

        let content = completionRowContent(for: candidate, context: "wikilink_note", query: "")

        XCTAssertNil(content.primaryMatchRange)
    }

    func testMatchRangeIsCaseInsensitive() {
        XCTAssertEqual(completionMatchRange(in: "Artificial Intelligence", query: "intel"), 11..<16)
        XCTAssertNil(completionMatchRange(in: "Artificial Intelligence", query: "xyz"))
        XCTAssertNil(completionMatchRange(in: "Artificial Intelligence", query: ""))
    }

    func testSpanKindCategoriesCoverExistingCaptureMarkerAndWikilinkKinds() {
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "route"), .route)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "task_block_id_route"), .route)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "pomodoro_route"), .route)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "sub_bullet_route"), .route)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "task_toggle_route"), .route)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "active_task_route"), .route)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "section"), .section)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "drawer"), .section)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "drawer_bullet"), .section)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "pomodoro_name"), .section)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "task_toggle_pomodoro_name"), .section)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "task_block_id"), .blockID)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "pomodoro_block_id"), .blockID)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "project_task_block_id"), .blockID)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "sub_bullet_block_id"), .blockID)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "task_toggle_block_id"), .blockID)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "active_task_block_id"), .blockID)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "schedule"), .schedule)
        // Bob's `%z` snooze range shares the schedule time-marker tint.
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "snooze"), .schedule)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "priority"), .priority)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "fresh"), .fresh)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "directive"), .directive)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "wikilink_delimiter"), .wikilinkDelimiter)
        XCTAssertEqual(
            captureSemanticCategory(forSpanKind: "wikilink_task_delimiter"), .wikilinkDelimiter
        )
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "wikilink_task_query"), .neutral)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "wikilink_target"), .wikilinkTarget)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "wikilink_heading"), .wikilinkHeading)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "wikilink_block_id"), .wikilinkBlock)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "wikilink_alias"), .wikilinkAlias)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "interactive_placeholder"), .interactivePlaceholder)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "task_toggle_explicit_toggle"), .explicitToggle)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "task_toggle_force_next"), .explicitToggle)
        XCTAssertEqual(
            captureSemanticCategory(forSpanKind: "project_note_marker"),
            .projectNoteSeal
        )
        XCTAssertEqual(
            captureSemanticCategory(forSpanKind: "project_note_offer_marker"),
            .projectNoteOfferSeal
        )
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "project_task_link_marker"), .explicitToggle)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "pomodoro_start"), .pomodoroStart)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "pomodoro_adjust"), .pomodoroStart)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "pomodoro_shift"), .pomodoroStart)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "pomodoro_close"), .pomodoroStart)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "pomodoro_split"), .pomodoroStart)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "pomodoro_merge"), .pomodoroStart)
        XCTAssertEqual(
            captureSemanticCategory(forSpanKind: "pomodoro_close_in_progress"),
            .pomodoroCloseInProgress
        )
        XCTAssertEqual(
            captureSemanticCategory(forSpanKind: "pomodoro_close_complete"),
            .pomodoroCloseComplete
        )
        XCTAssertEqual(
            captureSemanticCategory(forSpanKind: "task_complete_sigil"),
            .pomodoroCloseComplete
        )
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "task_complete_note"), .route)
        XCTAssertEqual(
            captureSemanticCategory(forSpanKind: "task_complete_block_id"),
            .blockID
        )
        XCTAssertEqual(
            captureSemanticCategory(forSpanKind: "pomodoro_close_drop"),
            .pomodoroCloseDrop
        )
        XCTAssertEqual(
            captureSemanticCategory(forSpanKind: "pomodoro_close_log_index"),
            .pomodoroCloseLog
        )
        XCTAssertEqual(
            captureSemanticCategory(forSpanKind: "pomodoro_start_drop"),
            .pomodoroStartDrop
        )
        // The retired `#now` span reads as neutral prose, like any
        // unrecognized kind.
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "now_tag"), .neutral)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "unrecognized_future_kind"), .neutral)
    }

    func testProjectNoteSpansPaintTheManilaChipPalette() {
        func span(_ kind: String, _ modifier: String?) -> CaptureSpan {
            CaptureSpan(start: 0, end: 1, kind: kind, projectNote: modifier)
        }

        // Create form: blue route, brown name, brown separator and seal.
        XCTAssertEqual(
            captureSemanticCategory(forSpan: span("task_block_id_route", "create")),
            .route
        )
        XCTAssertEqual(
            captureSemanticCategory(forSpan: span("project_note_separator", "create")),
            .projectNoteSeal
        )
        XCTAssertEqual(
            captureSemanticCategory(forSpan: span("task_block_id", "create")),
            .projectNoteName
        )
        XCTAssertEqual(
            captureSemanticCategory(forSpan: span("project_note_marker", "create")),
            .projectNoteSeal
        )

        // Offer form: the same route and name, but the `:` and `@` go green.
        XCTAssertEqual(captureSemanticCategory(forSpan: span("pomodoro_route", "offer")), .route)
        XCTAssertEqual(
            captureSemanticCategory(forSpan: span("project_note_separator", "offer")),
            .projectNoteOfferSeal
        )
        XCTAssertEqual(
            captureSemanticCategory(forSpan: span("pomodoro_block_id", "offer")),
            .projectNoteName
        )
        XCTAssertEqual(
            captureSemanticCategory(forSpan: span("project_note_offer_marker", "offer")),
            .projectNoteOfferSeal
        )

        // The Pomodoro name never carries the modifier and keeps its own color.
        XCTAssertEqual(captureSemanticCategory(forSpan: span("pomodoro_name", nil)), .section)
    }

    func testProjectNoteModifierOnOrdinaryBlockIDsIsAbsent() {
        // Without the modifier a block ID is the ordinary indigo ID, even for
        // the kinds that carry the name inside a project-note marker.
        XCTAssertEqual(
            captureSemanticCategory(forSpan: CaptureSpan(start: 0, end: 1, kind: "task_block_id")),
            .blockID
        )
        XCTAssertEqual(
            captureSemanticCategory(
                forSpan: CaptureSpan(start: 0, end: 1, kind: "pomodoro_block_id")
            ),
            .blockID
        )
        // A separator span with no modifier cannot say which form it seals.
        XCTAssertEqual(
            captureSemanticCategory(
                forSpan: CaptureSpan(start: 0, end: 1, kind: "project_note_separator")
            ),
            .neutral
        )
    }

    func testUnknownProjectNoteModifierGetsNoRecoloringAndUnknownKindsStayNeutral() {
        // A modifier newer than this app still gets the wash (the editor washes
        // any non-nil modifier) but recolors nothing: the block ID stays an
        // ordinary indigo ID and the separator stays neutral.
        XCTAssertEqual(
            captureSemanticCategory(
                forSpan: CaptureSpan(start: 0, end: 1, kind: "task_block_id", projectNote: "future")
            ),
            .blockID
        )
        XCTAssertEqual(
            captureSemanticCategory(
                forSpan: CaptureSpan(
                    start: 0, end: 1, kind: "project_note_separator", projectNote: "future"
                )
            ),
            .neutral
        )
        XCTAssertEqual(
            captureSemanticCategory(
                forSpan: CaptureSpan(
                    start: 0, end: 1, kind: "task_block_id_route", projectNote: "future"
                )
            ),
            .route
        )
        // A span kind this app does not know stays neutral whatever it carries.
        XCTAssertEqual(
            captureSemanticCategory(
                forSpan: CaptureSpan(
                    start: 0, end: 1, kind: "project_note_future_kind", projectNote: "create"
                )
            ),
            .neutral
        )
    }

    func testProjectNoteSpanModifierDecodesTolerantly() throws {
        let create = try JSONDecoder().decode(
            CaptureSpan.self,
            from: Data(
                #"{"start":25,"end":26,"kind":"project_note_marker","project_note":"create"}"#
                    .utf8
            )
        )
        XCTAssertEqual(create.projectNote, "create")
        XCTAssertEqual(captureSemanticCategory(forSpan: create), .projectNoteSeal)

        let offer = try JSONDecoder().decode(
            CaptureSpan.self,
            from: Data(
                #"{"start":25,"end":26,"kind":"project_note_offer_marker","project_note":"offer"}"#
                    .utf8
            )
        )
        XCTAssertEqual(offer.projectNote, "offer")

        // Older bob omits the key; a malformed value never fails the whole span.
        let older = try JSONDecoder().decode(
            CaptureSpan.self,
            from: Data(#"{"start":25,"end":26,"kind":"project_note_marker"}"#.utf8)
        )
        XCTAssertNil(older.projectNote)
        let malformed = try JSONDecoder().decode(
            CaptureSpan.self,
            from: Data(#"{"start":25,"end":26,"kind":"project_note_marker","project_note":7}"#.utf8)
        )
        XCTAssertNil(malformed.projectNote)
        XCTAssertEqual(malformed.kind, "project_note_marker")
    }

    func testNamedStartSpansReadAsTwoTones() {
        // `=3#bugs` colors the `=<X>` start pink and the name purple, with no
        // mapping change: the shared palette already resolves both span kinds.
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "pomodoro_start"), .pomodoroStart)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "pomodoro_name"), .section)
    }

    func testDrawerSpanTakesTheSectionColorFamilyAndTheRetiredSpanIsNeutral() {
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "drawer"), .section)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "sub_bullet_section"), .neutral)
    }

    func testCompletionContextParsesAllWireValuesAndRejectsUnknown() {
        XCTAssertEqual(CaptureCompletionContext(rawContext: "route"), .route)
        XCTAssertEqual(CaptureCompletionContext(rawContext: "section"), .section)
        XCTAssertEqual(CaptureCompletionContext(rawContext: "pomodoro_block_id"), .pomodoroBlockID)
        XCTAssertEqual(CaptureCompletionContext(rawContext: "project_task_block_id"), .projectTaskBlockID)
        XCTAssertEqual(CaptureCompletionContext(rawContext: "pomodoro_name"), .pomodoroName)
        XCTAssertEqual(CaptureCompletionContext(rawContext: "pomodoro_start_name"), .pomodoroStartName)
        XCTAssertEqual(
            CaptureCompletionContext(rawContext: "pomodoro_split_base"),
            .pomodoroSplitBase
        )
        XCTAssertEqual(
            CaptureCompletionContext(rawContext: "pomodoro_split_type"),
            .pomodoroSplitType
        )
        XCTAssertEqual(
            CaptureCompletionContext(rawContext: "pomodoro_merge_src"),
            .pomodoroMergeSource
        )
        XCTAssertEqual(
            CaptureCompletionContext(rawContext: "pomodoro_merge_dest"),
            .pomodoroMergeDestination
        )
        XCTAssertEqual(CaptureCompletionContext(rawContext: "task"), .task)
        XCTAssertEqual(CaptureCompletionContext(rawContext: "drawer"), .drawer)
        XCTAssertEqual(CaptureCompletionContext(rawContext: "active_task"), .activeTask)
        XCTAssertEqual(CaptureCompletionContext(rawContext: "relation_to"), .relationTo)
        XCTAssertEqual(CaptureCompletionContext(rawContext: "relation_from"), .relationFrom)
        XCTAssertEqual(CaptureCompletionContext(rawContext: "relation_label"), .relationLabel)
        XCTAssertEqual(CaptureCompletionContext(rawContext: "directive"), .directive)
        XCTAssertEqual(CaptureCompletionContext(rawContext: "snooze"), .snooze)
        XCTAssertNil(CaptureCompletionContext(rawContext: "now_tag"))
        XCTAssertEqual(CaptureCompletionContext(rawContext: "wikilink_note"), .wikilinkNote)
        XCTAssertEqual(CaptureCompletionContext(rawContext: "wikilink_heading"), .wikilinkHeading)
        XCTAssertEqual(CaptureCompletionContext(rawContext: "wikilink_block"), .wikilinkBlock)
        XCTAssertNil(CaptureCompletionContext(rawContext: "future_context"))
        XCTAssertNil(CaptureCompletionContext(rawContext: nil))
    }

    func testRelationToRowShowsAlreadyLinkedAndPrerequisiteBadges() {
        let candidate = CaptureCompletionCandidate(
            replacement: "~tasks:target",
            taskRef: "1:aaaa1111",
            blockID: "target",
            text: "Target",
            notePath: "tasks.md",
            locator: "tasks",
            alreadyLinked: true,
            existingLabel: "follow-up of",
            alsoPrerequisite: true
        )
        let content = completionRowContent(for: candidate, context: "relation_to", query: "")
        XCTAssertEqual(content.category, .relationSigil)
        XCTAssertEqual(content.contextLabel, "Links to")
        XCTAssertEqual(content.primaryText, "Target")
        XCTAssertEqual(content.badges, ["Already linked · follow-up of"])
    }

    func testRelationTieRowsShowTieBadges() {
        let prerequisite = CaptureCompletionCandidate(
            replacement: "~tasks:target",
            taskRef: "1:aaaa1111",
            blockID: "target",
            text: "Target",
            notePath: "tasks.md",
            locator: "tasks",
            dependencyTie: "prerequisite"
        )
        let prerequisiteContent = completionRowContent(
            for: prerequisite,
            context: "relation_to",
            query: ""
        )
        XCTAssertEqual(prerequisiteContent.badges, ["Prerequisite · ~ needs a label"])

        let dependent = CaptureCompletionCandidate(
            replacement: "~tasks:follower",
            taskRef: "2:bbbb2222",
            blockID: "follower",
            text: "Follower",
            notePath: "tasks.md",
            locator: "tasks",
            dependencyTie: "dependent"
        )
        let dependentContent = completionRowContent(
            for: dependent,
            context: "relation_from",
            query: ""
        )
        XCTAssertEqual(dependentContent.badges, ["Waits on this · ~ needs a label"])

        let labelled = CaptureCompletionCandidate(
            replacement: "~tasks:target",
            taskRef: "1:aaaa1111",
            blockID: "target",
            text: "Target",
            notePath: "tasks.md",
            locator: "tasks",
            alreadyLinked: true,
            existingLabel: "follow-up of",
            dependencyTie: "prerequisite"
        )
        let labelledContent = completionRowContent(
            for: labelled,
            context: "relation_to",
            query: ""
        )
        XCTAssertEqual(labelledContent.badges, ["Already linked · follow-up of"])
    }

    func testDependencyPlainLinkRowsShowReplacementBadges() {
        let dependency = CaptureCompletionCandidate(
            replacement: "&tasks:peer",
            taskRef: "1:aaaa1111",
            blockID: "peer",
            text: "Peer",
            notePath: "tasks.md",
            locator: "tasks",
            plainLink: "both"
        )
        let dependencyContent = completionRowContent(
            for: dependency,
            context: "task_dependency",
            query: ""
        )
        XCTAssertEqual(dependencyContent.badges, ["Linked · & replaces the link"])

        let blocked = CaptureCompletionCandidate(
            replacement: "*tasks:peer",
            taskRef: "2:bbbb2222",
            blockID: "peer",
            text: "Peer",
            notePath: "tasks.md",
            locator: "tasks",
            plainLink: "from"
        )
        let blockedContent = completionRowContent(for: blocked, context: "blocked_task", query: "")
        XCTAssertEqual(blockedContent.badges, ["Linked · * replaces the link"])
    }

    func testRelationLabelRowUsesMatchCount() {
        let candidate = CaptureCompletionCandidate(
            replacement: "|\"follow-up of\"",
            label: "follow-up of",
            matchCount: 4
        )
        let content = completionRowContent(for: candidate, context: "relation_label", query: "follow")
        XCTAssertEqual(content.category, .relationLabel)
        XCTAssertEqual(content.primaryText, "follow-up of")
        XCTAssertEqual(content.secondaryText, "4")
    }

    func testRelationLabelSuccessorCandidateGetsOffersCapsule() {
        let candidate = CaptureCompletionCandidate(
            replacement: "|\"starts after\"",
            label: "starts after",
            offersSource: true
        )
        let content = completionRowContent(
            for: candidate, context: "relation_label", query: "starts")

        XCTAssertEqual(content.category, .relationSuccessorLabel)
        XCTAssertEqual(content.symbolName, "link")
        XCTAssertEqual(content.primaryText, "starts after")
        XCTAssertEqual(content.badges, ["offers"])
        XCTAssertEqual(content.accessibilityHint, "Inserts this successor-offer relation label.")
    }

    func testRelationLabelThatOnlyHoldsAgentsGetsItsOwnCapsule() {
        let candidate = CaptureCompletionCandidate(
            replacement: "|\"waits for\"",
            label: "waits for",
            holdsAgent: true
        )
        let content = completionRowContent(
            for: candidate, context: "relation_label", query: "waits")

        XCTAssertEqual(content.category, .relationSuccessorLabel)
        XCTAssertEqual(content.symbolName, "hourglass")
        XCTAssertEqual(content.primaryText, "waits for")
        XCTAssertEqual(content.badges, ["holds agents"])
        XCTAssertEqual(content.accessibilityHint, "Inserts this agent-wait relation label.")
    }

    func testRelationSuccessorOfferSpanUsesItsOwnItalicTint() {
        let span = CaptureSpan(
            start: 0,
            end: 12,
            kind: "relation_label",
            offersSource: true
        )

        XCTAssertEqual(captureSemanticCategory(forSpan: span), .relationSuccessorLabel)
        XCTAssertTrue(CaptureSemanticCategory.relationSuccessorLabel.isItalic)
    }

    func testRetiredNowTagContextFallsBackToNeutral() {
        let candidate = CaptureCompletionCandidate(
            replacement: "#now",
            label: "#now",
            kind: "tag",
            text: "This week's bet"
        )
        let content = completionRowContent(for: candidate, context: "now_tag", query: "")

        XCTAssertEqual(content.category, .neutral)
        XCTAssertEqual(content.symbolName, "text.cursor")
        XCTAssertEqual(content.primaryText, "#now")
        XCTAssertEqual(content.badges, [])
    }

    func testActiveTaskRowCarriesNoNowBadge() {
        let candidate = CaptureCompletionCandidate(
            replacement: "sase:ready",
            route: "sase",
            blockID: "ready",
            statusSymbol: " ",
            statusName: "Todo",
            statusType: "TODO",
            text: "Ready task"
        )
        let content = completionRowContent(for: candidate, context: "active_task", query: "")

        XCTAssertEqual(content.badges, ["Not queued"])
    }

    func testActiveTaskWithoutNowOmitsNowBadge() {
        let candidate = CaptureCompletionCandidate(
            replacement: "sase:plain",
            route: "sase",
            blockID: "plain",
            statusSymbol: "*",
            statusName: "Next",
            statusType: "ON_HOLD",
            text: "Plain task"
        )
        let content = completionRowContent(for: candidate, context: "active_task", query: "")

        XCTAssertFalse(content.badges.contains("NOW"))
    }

    func testMiddleTruncatedPathReturnsInputUnchangedWhenWithinBudget() {
        XCTAssertEqual(middleTruncatedPath("sase.md", maxLength: 40), "sase.md")
        XCTAssertEqual(middleTruncatedPath("Projects/Alpha.md", maxLength: 18), "Projects/Alpha.md")
    }

    func testMiddleTruncatedPathPreservesBasenameAndCollapsesDirectory() {
        let path = "Projects/Deeply/Nested/Structure/For/Testing/Truncation/Alpha.md"
        let result = middleTruncatedPath(path, maxLength: 30)

        XCTAssertEqual(result.count, 30)
        XCTAssertTrue(result.hasSuffix("/Alpha.md"))
        XCTAssertTrue(result.contains("\u{2026}"))
    }

    func testMiddleTruncatedPathCollapsesDirectoryEntirelyWhenBudgetIsTiny() {
        let path = "Projects/Deeply/Nested/Structure/Alpha.md"
        let result = middleTruncatedPath(path, maxLength: 10)

        XCTAssertEqual(result, "\u{2026}/Alpha.md")
        XCTAssertLessThanOrEqual(result.count, 10)
    }

    func testMiddleTruncatedPathShowsOneDirectoryCharacterWhenBudgetAllowsExactlyOne() {
        let path = "Projects/Deeply/Nested/Structure/Alpha.md"
        let result = middleTruncatedPath(path, maxLength: 11)

        XCTAssertEqual(result, "P\u{2026}/Alpha.md")
        XCTAssertEqual(result.count, 11)
    }

    func testMiddleTruncatedPathTruncatesBasenameItselfWhenLongerThanBudget() {
        let path = "Projects/an-extremely-long-note-name-that-cannot-fit.md"
        let result = middleTruncatedPath(path, maxLength: 20)

        XCTAssertEqual(result.count, 20)
        XCTAssertFalse(result.contains("/"))
        XCTAssertTrue(result.contains("\u{2026}"))
    }

    func testMiddleTruncatedPathWithoutSlashFallsBackToPlainMiddleTruncation() {
        let result = middleTruncatedPath("abcdefghijklmnopqrstuvwxyz", maxLength: 10)

        XCTAssertEqual(result.count, 10)
        XCTAssertTrue(result.hasPrefix("abcd"))
        XCTAssertTrue(result.hasSuffix("wxyz") || result.hasSuffix("vwxyz"))
    }

    func testMiddleTruncatedPathHandlesDegenerateTinyBudget() {
        XCTAssertEqual(middleTruncatedPath("abcdefghij", maxLength: 1), "\u{2026}")
        XCTAssertEqual(middleTruncatedPath("abcdefghij", maxLength: 0), "abcdefghij")
    }

    func testOverrideCompleteFixtureDecodesKeepsLedgerAndRunning() throws {
        let response = try decodeCompletionFixture("pomodoro-start-override-complete.json")

        XCTAssertEqual(response.context, "pomodoro_start_name")
        let override = try XCTUnwrap(response.overrideInfo)
        XCTAssertTrue(override.keepsLedger)
        let running = try XCTUnwrap(override.running)
        XCTAssertEqual(running.pomodoroName, "CAPTURE")
        XCTAssertEqual(running.line, 5)
        XCTAssertEqual(running.timeRange, "0920-0945")
        XCTAssertNil(running.homes, "named legacy payload keeps decoding without homes")
        XCTAssertEqual(response.candidates.count, 4)
    }

    func testUnnamedOverrideCompleteFixtureDecodesHomesAndKeepsLedgerStatus() throws {
        let response = try decodeCompletionFixture("pomodoro-start-override-complete-unnamed.json")

        let override = try XCTUnwrap(response.overrideInfo)
        XCTAssertTrue(override.keepsLedger)
        let running = try XCTUnwrap(override.running)
        XCTAssertNil(running.pomodoroName)
        XCTAssertEqual(running.homes?.label, "sase")
        XCTAssertEqual(running.homes?.chip, "sase")
        XCTAssertEqual(
            pomodoroStartPickerStatus(override: override),
            "Pick a Pomodoro to take over sase's 0900–0930"
        )
    }

    func testOverrideCompleteFreshFixtureDecodesFreshLedger() throws {
        let response = try decodeCompletionFixture("pomodoro-start-override-complete-fresh.json")

        let override = try XCTUnwrap(response.overrideInfo)
        XCTAssertFalse(override.keepsLedger)
        XCTAssertEqual(override.running?.pomodoroName, "CAPTURE")
        XCTAssertEqual(override.running?.timeRange, "0920-0945")
        XCTAssertNil(override.running?.homes, "named legacy payload keeps decoding without homes")
    }

    func testUnnamedFreshOverrideCompleteFixtureDecodesHomesAndStatus() throws {
        let response = try decodeCompletionFixture("pomodoro-start-override-complete-fresh-unnamed.json")

        let override = try XCTUnwrap(response.overrideInfo)
        XCTAssertFalse(override.keepsLedger)
        let running = try XCTUnwrap(override.running)
        XCTAssertNil(running.pomodoroName)
        XCTAssertEqual(running.homes?.label, "sase")
        XCTAssertEqual(running.homes?.chip, "sase")
        XCTAssertEqual(
            pomodoroStartPickerStatus(override: override),
            "Pick a Pomodoro to start now · sase returns to first future"
        )
    }

    func testRunningStartNameFixtureCarriesOverride() throws {
        let response = try decodeCompletionFixture("pomodoro-start-named-complete-running.json")

        XCTAssertEqual(response.context, "pomodoro_start_name")
        let override = try XCTUnwrap(response.overrideInfo)
        XCTAssertTrue(override.keepsLedger)
        XCTAssertEqual(override.running?.pomodoroName, "BUGS")
        XCTAssertEqual(override.running?.line, 7)
        XCTAssertEqual(override.running?.timeRange, "0840-0905")
    }

    func testRecordValueRowsSurfaceRuleGloss() throws {
        let response = try decodeCompletionFixture("record-complete-rule-effects.json")
        let liked = try XCTUnwrap(response.candidates.first { $0.recordValue == "liked" })
        let content = completionRowContent(for: liked, context: "record_value", query: "")
        XCTAssertEqual(content.primaryText, "Liked")
        XCTAssertEqual(
            content.detailText,
            "A trail we hiked and would recommend. · → Day hike · ✦ Location"
        )
        XCTAssertEqual(
            content.accessibilityHint,
            "Sets this field value. A trail we hiked and would recommend. · → Day hike · ✦ Location"
        )

        let toTry = try XCTUnwrap(response.candidates.first { $0.recordValue == "to_try" })
        let toTryContent = completionRowContent(for: toTry, context: "record_value", query: "")
        XCTAssertEqual(
            toTryContent.detailText,
            "A trail we have not hiked but want to try. · → Planned"
        )
    }

    func testRecordValueAreaRowsKeepBreadcrumbAndHue() throws {
        let response = try decodeCompletionFixture("record-complete-area.json")
        let love = try XCTUnwrap(response.candidates.first { $0.recordValue == "[[love]]" })
        let content = completionRowContent(for: love, context: "record_value", query: "")
        XCTAssertEqual(content.primaryText, "Love")
        XCTAssertEqual(content.secondaryText, "Dev › Love")
        XCTAssertEqual(love.hue, .green)
    }

    private func decodeCompletionFixture(_ name: String) throws -> CaptureCompletionResponse {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        let text = try String(contentsOf: fixtures.appendingPathComponent(name), encoding: .utf8)
        return try JSONDecoder().decode(CaptureCompletionResponse.self, from: Data(text.utf8))
    }
}
