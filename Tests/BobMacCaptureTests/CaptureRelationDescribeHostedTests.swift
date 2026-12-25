import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// The naming question for a new relation label, driven through real key
/// routing. `fake-bob` answers with real Bob output recorded by
/// `Scripts/generate-relation-describe-fixtures.sh`.
@MainActor
final class CaptureRelationDescribeHostedTests: XCTestCase {
    private static let token = "New task ~tasks:target"
    private static let new = token + "|\"builds on\""
    private static let sentence = "It uses the other task's code."
    private static let describeCall =
        "argv=relations describe --via bob-mac-capture --format json -- builds on " + sentence

    private typealias Chord = (key: UInt16, modifiers: NSEvent.ModifierFlags)
    private static let answers: [Chord] = [
        (Key.return, []), (Key.tab, []), (Key.d, .control), (Key.escape, []),
    ]
    private static let unused: [Chord] = [
        (Key.tab, .shift), (Key.down, []), (Key.up, []), (Key.r, .control),
        (Key.return, .command),
    ]

    private enum Key {
        static let `return`: UInt16 = 36
        static let tab: UInt16 = 48
        static let escape: UInt16 = 53
        static let d: UInt16 = 2
        static let r: UInt16 = 15
        static let down: UInt16 = 125
        static let up: UInt16 = 126
    }

    nonisolated(unsafe) private var directory = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("relation-describe-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - From the card

    func testReturnOnANewLabelAsksThenSavesAndLinks() async throws {
        let hosted = try await openQuestion(typing: "builds on")
        defer { hosted.close() }
        let model = hosted.model

        XCTAssertEqual(model.relationLabelPrompt?.describe?.label, "builds on")
        XCTAssertEqual(model.plainDraft, Self.token + "|")
        XCTAssertEqual(model.relationLabelFieldText, "")
        XCTAssertEqual(
            model.relationLabelFooterItems.map { "\($0.keycap) \($0.label)" },
            ["↩ save and link", "⌃D use once, no description", "esc back"])

        XCTAssertNil(press(hosted, Key.return))
        XCTAssertEqual(
            model.relationLabelPrompt?.noticeMessage, CaptureRelationLabelQuestion.emptyMessage)
        XCTAssertFalse(hosted.record.contains("relations describe"), hosted.record)

        model.updateRelationLabelField("  It uses the  other task's code. ")
        XCTAssertNil(model.relationLabelPrompt?.noticeMessage)
        XCTAssertNil(press(hosted, Key.return))
        await waitUntil { !model.relationLabelPromptVisible }

        XCTAssertEqual(model.plainDraft, Self.new)
        XCTAssertTrue(hosted.record.contains(Self.describeCall + "\n"), hosted.record)
        await waitUntil { self.readyPreview(model) != nil }
        XCTAssertEqual(readyPreview(model).map(CaptureUndescribedRelation.labels), [])
    }

    func testASentenceOverTheLimitCannotBeSaved() async throws {
        let hosted = try await openQuestion(typing: "builds on")
        defer { hosted.close() }
        let model = hosted.model

        model.updateRelationLabelField(
            String(repeating: "a", count: CaptureRelationLabelSentence.limit + 2))
        XCTAssertFalse(model.relationLabelPromptCanSubmit)
        XCTAssertEqual(
            model.relationLabelDescribeSentence?.limitMessage, "2 over the 140-character limit")
        XCTAssertEqual(model.relationLabelFooterItems.first?.label, "too long")
        XCTAssertNil(press(hosted, Key.return))
        XCTAssertEqual(model.relationLabelPrompt?.isSaving, false)
        XCTAssertFalse(hosted.record.contains("relations describe"), hosted.record)
    }

    func testARefusedSaveKeepsTheSentenceAndTheDraft() async throws {
        for (mode, message) in [
            ("refuse", nil), ("skew", CaptureRelationLabelQuestion.updateMessage),
        ] {
            let hosted = try await openQuestion(
                typing: "builds on", environment: ["FAKE_BOB_RELATIONS_DESCRIBE": mode])
            defer { hosted.close() }
            let model = hosted.model

            model.updateRelationLabelField(Self.sentence)
            XCTAssertNil(press(hosted, Key.return))
            await waitUntil { model.relationLabelPrompt?.errorMessage != nil }

            XCTAssertEqual(model.relationLabelPrompt?.isSaving, false, mode)
            XCTAssertEqual(model.relationLabelFieldText, Self.sentence, mode)
            XCTAssertEqual(model.plainDraft, Self.token + "|", mode)
            if let message {
                XCTAssertEqual(model.relationLabelPrompt?.errorMessage, message)
            }
            // Editing the sentence clears Bob's reason.
            model.updateRelationLabelField(Self.sentence + "!")
            XCTAssertNil(model.relationLabelPrompt?.errorMessage, mode)
        }
    }

    func testASavedSentenceIsTheSameAsAnUnchangedOne() async throws {
        let hosted = try await openQuestion(
            typing: "builds on", environment: ["FAKE_BOB_RELATIONS_DESCRIBE": "unchanged"])
        defer { hosted.close() }

        hosted.model.updateRelationLabelField(Self.sentence)
        XCTAssertNil(press(hosted, Key.return))
        await waitUntil { !hosted.model.relationLabelPromptVisible }
        XCTAssertEqual(hosted.model.plainDraft, Self.new)
    }

    func testControlDUsesTheLabelOnceWithoutASentence() async throws {
        let hosted = try await openQuestion(typing: "builds on")
        defer { hosted.close() }

        XCTAssertNil(press(hosted, Key.d, .control))
        XCTAssertFalse(hosted.model.relationLabelPromptVisible)
        XCTAssertEqual(hosted.model.plainDraft, Self.token + "||\"builds on\"")
        XCTAssertFalse(hosted.record.contains("relations describe"), hosted.record)
    }

    func testTabLinksTheCloseMatchInstead() async throws {
        let hosted = try await openQuestion(typing: "follow-up")
        defer { hosted.close() }
        let model = hosted.model

        XCTAssertEqual(model.relationLabelDescribeSuggestion?.label, "follow-up of")
        XCTAssertEqual(
            model.relationLabelDescribeSuggestionRow?.description,
            "It continues the other task's work.")
        XCTAssertNil(press(hosted, Key.tab))
        XCTAssertFalse(model.relationLabelPromptVisible)
        XCTAssertEqual(model.plainDraft, Self.token + "|\"follow-up of\"")
        XCTAssertFalse(hosted.record.contains("relations describe"), hosted.record)
    }

    /// The flipped sentence is on screen before Return commits it.
    func testTabOnAnInverseTurnsTheLinkAroundAndGoesBackToTheList() async throws {
        let hosted = try await openQuestion(typing: "supersedes")
        defer { hosted.close() }
        let model = hosted.model
        let flipped = "New task ~~tasks:target"

        XCTAssertEqual(model.relationLabelDescribeSuggestion?.flipsDirection, true)
        XCTAssertNil(press(hosted, Key.tab))
        XCTAssertNotNil(model.relationLabelPrompt)
        XCTAssertNil(model.relationLabelPrompt?.describe)
        XCTAssertEqual(model.relationLabelPrompt?.direction, .linkedFrom)
        XCTAssertEqual(model.relationLabelFieldText, "superseded by")
        XCTAssertTrue(model.plainDraft.hasPrefix(flipped), model.plainDraft)
        XCTAssertFalse(model.plainDraft.contains("superseded"), model.plainDraft)

        await waitUntil { model.relationLabelPrompt?.catalogLoaded == true }
        XCTAssertNil(press(hosted, Key.return))
        await waitUntil { !model.relationLabelPromptVisible }
        XCTAssertEqual(model.plainDraft, flipped + "|\"superseded by\"")
        XCTAssertFalse(hosted.record.contains("relations describe"), hosted.record)
    }

    func testEscapeGoesBackToTheListWithTheQuery() async throws {
        let hosted = try await openQuestion(typing: "builds on")
        defer { hosted.close() }
        let model = hosted.model

        model.updateRelationLabelField("Half a sentence")
        XCTAssertNil(press(hosted, Key.escape))
        XCTAssertNil(model.relationLabelPrompt?.describe)
        XCTAssertEqual(model.relationLabelFieldText, "builds on")
        XCTAssertNil(press(hosted, Key.escape))
        XCTAssertFalse(model.relationLabelPromptVisible)
        XCTAssertEqual(model.plainDraft, Self.token + "|")
    }

    /// A one-off label and a label from the list are never questioned.
    func testOneOffAndListedLabelsAreNotAsked() async throws {
        let once = try await openCard(typing: "builds on")
        defer { once.close() }
        XCTAssertNil(press(once, Key.d, .control))
        XCTAssertEqual(once.model.relationLabelPrompt?.oneOff, true)
        XCTAssertNil(press(once, Key.return))
        await waitUntil { !once.model.relationLabelPromptVisible }
        XCTAssertEqual(once.model.plainDraft, Self.token + "||\"builds on\"")

        let listed = try await openCard(typing: "")
        defer { listed.close() }
        XCTAssertTrue(listed.model.relationLabelRowsHaveMeanings)
        XCTAssertNil(press(listed, Key.tab))
        XCTAssertFalse(listed.model.relationLabelPromptVisible)
        XCTAssertEqual(listed.model.plainDraft, Self.token + "|\"follow-up of\"")
    }

    func testHeldAndUnusedKeysNeverAnswerTheQuestion() async throws {
        let hosted = try await openQuestion(typing: "follow-up")
        defer { hosted.close() }
        let model = hosted.model
        model.updateRelationLabelField(Self.sentence)

        for chord in Self.answers {
            XCTAssertNil(press(hosted, chord.key, chord.modifiers, held: true))
        }
        for chord in Self.unused {
            XCTAssertNil(press(hosted, chord.key, chord.modifiers))
        }
        XCTAssertEqual(model.relationLabelPrompt?.describe?.text, Self.sentence)
        XCTAssertNil(model.relationLabelPrompt?.rename)
        XCTAssertEqual(model.relationLabelPrompt?.isSaving, false)
    }

    func testASaveOutlivesTheCard() async throws {
        let hosted = try await openQuestion(
            typing: "builds on", environment: ["FAKE_BOB_RELATIONS_DESCRIBE_DELAY_SECONDS": "0.3"])
        let model = hosted.model
        model.updateRelationLabelField(Self.sentence)
        XCTAssertNil(press(hosted, Key.return))
        XCTAssertEqual(model.relationLabelPrompt?.isSaving, true)
        await waitUntil { hosted.record.contains(Self.describeCall) }
        hosted.close()

        await waitUntil {
            FileManager.default.fileExists(atPath: hosted.recordURL.path + ".described")
        }
    }

    // MARK: - From the draft

    func testAWarnedDraftOffersTheQuestionAndRefreshesItsPreview() async throws {
        let hosted = try editor(draft: Self.new)
        defer { hosted.close() }
        let model = hosted.model
        await waitUntil { self.offeredLabels(model) == ["builds on"] }
        XCTAssertNotNil(model.undescribedRelation("builds on"))

        XCTAssertTrue(model.describeDraftRelationLabel("builds on"))
        XCTAssertEqual(model.relationLabelPrompt?.describe?.origin, .draft)
        XCTAssertEqual(model.relationLabelFooterItems.first?.label, "save")
        model.updateRelationLabelField(Self.sentence)
        XCTAssertNil(press(hosted, Key.return))
        await waitUntil { !model.relationLabelPromptVisible }

        XCTAssertEqual(model.plainDraft, Self.new)
        XCTAssertTrue(hosted.record.contains(Self.describeCall), hosted.record)
        await waitUntil { self.offeredLabels(model) == [] }
    }

    /// Leaving the question refreshes the draft, and its gold comes back with
    /// Bob's fresh reading: after a save, and after Escape and a new key.
    func testAMarkedDraftKeepsItsGoldThroughTheQuestion() async throws {
        let marks = #"[{"header_range":[0,3],"body_ranges":[]}]"#
        let hosted = try editor(
            draft: Self.new, environment: ["FAKE_BOB_RELATION_TODO_MARKS": marks])
        defer { hosted.close() }
        let model = hosted.model
        func gold() -> [String] {
            let text = model.attributedDraft
            return text.runs.filter { $0.backgroundColor == TodoMarkPalette.background }
                .map { String(text[$0.range].characters) }
        }
        await waitUntil { self.offeredLabels(model) == ["builds on"] && gold() == ["New"] }

        XCTAssertTrue(model.describeDraftRelationLabel("builds on"))
        XCTAssertNil(press(hosted, Key.escape))
        XCTAssertFalse(model.relationLabelPromptVisible)
        XCTAssertEqual(model.focusRequest.target, .editor)
        await waitUntil { self.offeredLabels(model) == ["builds on"] && gold() == ["New"] }

        XCTAssertTrue(model.describeDraftRelationLabel("builds on"))
        model.updateRelationLabelField(Self.sentence)
        XCTAssertNil(press(hosted, Key.return))
        await waitUntil { !model.relationLabelPromptVisible }
        XCTAssertEqual(model.focusRequest.target, .editor)
        await waitUntil { self.offeredLabels(model) == [] && gold() == ["New"] }
        XCTAssertEqual(model.plainDraft, Self.new)
        XCTAssertEqual(hosted.shown, Self.new + "|")
        XCTAssertEqual(hosted.writes, [])
    }

    func testControlDInTheDraftsQuestionHidesTheLabel() async throws {
        let hosted = try editor(draft: Self.new)
        defer { hosted.close() }
        let model = hosted.model
        await waitUntil { self.offeredLabels(model) == ["builds on"] }

        // Pressed before Bob's one-off form arrived, it waits for it.
        XCTAssertTrue(model.describeDraftRelationLabel("builds on"))
        XCTAssertNil(press(hosted, Key.d, .control))
        await waitUntil { !model.relationLabelPromptVisible }
        XCTAssertEqual(model.plainDraft, Self.token + "||\"builds on\"")
        XCTAssertFalse(hosted.record.contains("relations describe"), hosted.record)
    }

    func testCapturingAWarnedDraftAsksOnceThenLetsBobDecide() async throws {
        let hosted = try editor(draft: Self.new)
        defer { hosted.close() }
        let model = hosted.model
        await waitUntil { self.offeredLabels(model) == ["builds on"] }

        model.submit(openAfterCapture: false)
        XCTAssertEqual(model.relationLabelPrompt?.describe?.label, "builds on")
        XCTAssertEqual(hosted.writes, [])

        XCTAssertNil(press(hosted, Key.escape))
        XCTAssertFalse(model.relationLabelPromptVisible)
        XCTAssertEqual(model.plainDraft, Self.new)
        await waitUntil { self.offeredLabels(model) == ["builds on"] }
        model.submit(openAfterCapture: false)
        XCTAssertFalse(model.relationLabelPromptVisible)
        await waitUntil { hosted.writes.count == 1 }
    }

    /// After Bob starts refusing new labels, the same question answers the
    /// refusal in place of a bare error.
    func testARefusedDraftOffersTheQuestion() async throws {
        let hosted = try editor(
            draft: Self.new, environment: ["FAKE_BOB_RELATION_DESCRIBE": "refuse"])
        defer { hosted.close() }
        let model = hosted.model
        await waitUntil { model.undescribedRelationRefusal != nil }
        XCTAssertEqual(model.undescribedRelationRefusal?.label, "builds on")
        XCTAssertNil(model.errorMessage)

        model.submit(openAfterCapture: false)
        XCTAssertEqual(model.relationLabelPrompt?.describe?.label, "builds on")
        model.updateRelationLabelField(Self.sentence)
        XCTAssertNil(press(hosted, Key.return))
        await waitUntil { self.readyPreview(model) != nil }
        XCTAssertNil(model.undescribedRelationRefusal)
        XCTAssertEqual(hosted.writes, [])
    }

    func testAnEditedDraftDropsTheOffer() async throws {
        let hosted = try editor(
            draft: Self.new, environment: ["FAKE_BOB_RELATION_DESCRIBE": "refuse"])
        defer { hosted.close() }
        await waitUntil { hosted.model.undescribedRelationRefusal != nil }
        hosted.textView.string = "Buy milk"
        hosted.sync()
        XCTAssertNil(hosted.model.undescribedRelationRefusal)
        XCTAssertFalse(hosted.model.describeDraftRelationLabel("builds on"))
        XCTAssertFalse(hosted.model.relationLabelPromptVisible)
    }

    // MARK: - Router

    func testQuestionKeyRouting() {
        let router = CaptureKeyCommandRouter()
        var question = CaptureKeyRoutingContext(relationLabelPromptVisible: true)
        question.relationLabelDescribeActive = true
        func command(
            _ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = [], held: Bool = false,
            in context: CaptureKeyRoutingContext
        ) -> CaptureKeyCommand? {
            router.command(
                for: Self.event(keyCode, modifiers, held: held), context: context)
        }

        XCTAssertEqual(command(Key.return, in: question), .submitRelationLabelPrompt)
        XCTAssertEqual(command(Key.tab, in: question), .useRelationLabelSuggestion)
        XCTAssertEqual(command(Key.d, .control, in: question), .useRelationLabelOnce)
        XCTAssertEqual(command(Key.escape, in: question), .cancelRelationLabelPrompt)
        for (key, modifiers) in Self.unused {
            XCTAssertEqual(command(key, modifiers, in: question), .consumeKey, "\(key)")
        }
        for (key, modifiers) in Self.answers {
            XCTAssertEqual(
                command(key, modifiers, held: true, in: question), .consumeKey, "\(key)")
        }
        // Keys that open, flip, or hide things in the list are plain text here.
        let typed: [(String, UInt16)] = [("~", 50), ("=", 24), ("|", 42)]
        for (character, keyCode) in typed {
            XCTAssertNil(
                router.command(
                    for: Self.event(keyCode, characters: character), context: question),
                character)
        }

        question.relationLabelFieldHasMarkedText = true
        for key in [Key.return, Key.tab, Key.escape] {
            XCTAssertNil(command(key, in: question), "\(key)")
        }
    }

    // MARK: - Room for the list

    func testTheListShrinksBeforeTheCardIsClipped() {
        func height(twoLines: Bool = true, room: CGFloat, chrome: CGFloat?) -> CGFloat {
            RelationLabelListHeightPolicy(
                hasTwoLineRows: twoLines, cardRoom: room, cardChromeHeight: chrome
            ).maximumHeight
        }
        XCTAssertEqual(height(room: 700, chrome: 240), 252)
        XCTAssertEqual(height(room: 700, chrome: nil), 252)
        XCTAssertEqual(height(twoLines: false, room: 700, chrome: 240), 156)
        XCTAssertEqual(height(room: 400, chrome: 240), 160)
        XCTAssertEqual(height(twoLines: false, room: 380, chrome: 240), 140)
        // One whole row always shows.
        XCTAssertEqual(height(room: 200, chrome: 240), 54)
        // Five rows, their spacing, and the padding fit without scrolling.
        let rows = CGFloat(CapturePanelLayout.completionVisibleRows)
        XCTAssertLessThanOrEqual(
            rows * CapturePanelLayout.completionRowHeight
                + (rows - 1) * RelationLabelListHeightPolicy.rowSpacing
                + 2 * RelationLabelListHeightPolicy.padding,
            CapturePanelLayout.completionViewportHeight)
    }

    // MARK: - Helpers

    private func editor(
        draft: String, environment: [String: String] = [:]
    ) throws -> HostedCaptureEditor {
        let recordURL = directory.appendingPathComponent("\(UUID().uuidString).log")
        // `|` marks the caret in this helper, so the draft is set afterwards.
        let hosted = try HostedCaptureEditor(
            Self.token + "|", recordURL: recordURL,
            environment: ["FAKE_BOB_RELATION_DESCRIBE": "1"].merging(environment) { $1 })
        if draft != Self.token {
            hosted.textView.string = draft
            hosted.textView.setSelectedRange(
                NSRange(location: (draft as NSString).length, length: 0))
            hosted.sync()
        }
        return hosted
    }

    /// `|` after the task opens the card; `label` is what the field holds.
    private func openCard(
        typing label: String, environment: [String: String] = [:]
    ) async throws -> HostedCaptureEditor {
        let hosted = try editor(draft: Self.token, environment: environment)
        let model = hosted.model
        hosted.type("|")
        await waitUntil { model.relationLabelPrompt?.catalogLoaded == true }
        if !label.isEmpty {
            model.updateRelationLabelField(label)
        }
        return hosted
    }

    private func openQuestion(
        typing label: String, environment: [String: String] = [:]
    ) async throws -> HostedCaptureEditor {
        let hosted = try await openCard(typing: label, environment: environment)
        XCTAssertNil(press(hosted, Key.return))
        await waitUntil { hosted.model.relationLabelDescribeIsActive }
        return hosted
    }

    /// Nil when the panel handled the key.
    private func press(
        _ hosted: HostedCaptureEditor, _ keyCode: UInt16,
        _ modifiers: NSEvent.ModifierFlags = [], held: Bool = false
    ) -> NSEvent? {
        hosted.controller.routeKeyDown(Self.event(keyCode, modifiers, held: held))
    }

    private static func event(
        _ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = [], held: Bool = false,
        characters: String = ""
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: held,
            keyCode: keyCode)!
    }

    private func readyPreview(_ model: CapturePanelModel) -> CaptureCommandSuccess? {
        guard case .ready(let success) = model.previewState else { return nil }
        return success
    }

    private func offeredLabels(_ model: CapturePanelModel) -> [String]? {
        readyPreview(model).map(CaptureUndescribedRelation.labels)
    }

    private func waitUntil(
        timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line,
        _ condition: @escaping () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("Condition not met before timeout", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }
}
