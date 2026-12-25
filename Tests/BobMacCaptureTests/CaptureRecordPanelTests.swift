import AppKit
import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureRecordPanelTests: XCTestCase {
    private let incompleteDraft = "Ramen Nagi @eat/"
    private let completeDraft =
        "Ramen Nagi @eat/\n- status:: liked\n- category:: Ramen\n- location:: Clark"
    private let routeCompletionFixture = "capture-complete-alias-tip-route-filtered.json"

    private func fakeBobPath() -> String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }

    private func makeModel(
        parseFixture: String,
        completionFixture: String,
        draft: String,
        recordPath: URL,
        completionDelay: String? = nil,
        bobDelay: String? = nil
    ) -> CapturePanelModel {
        var environment = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_RECORD_ASSIST": "1",
            "FAKE_BOB_PARSE_FIXTURE": parseFixture,
            "FAKE_BOB_CAPTURE_COMPLETE_FIXTURE": completionFixture,
            "FAKE_BOB_RECORD_PATH": recordPath.path,
        ]
        if let completionDelay {
            environment["FAKE_BOB_CAPTURE_COMPLETE_DELAY_SECONDS"] = completionDelay
        }
        if let bobDelay {
            environment["FAKE_BOB_DELAY_SECONDS"] = bobDelay
        }
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: fakeBobPath(),
            environment: environment
        )
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        return model
    }

    private func makeRouteModel(recordPath: URL) -> CapturePanelModel {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_ALIAS_TIP_ANCHOR": "1",
                "FAKE_BOB_CAPTURE_COMPLETE_FIXTURE": routeCompletionFixture,
                "FAKE_BOB_RECORD_ASSIST": "1",
                "FAKE_BOB_RECORD_PATH": recordPath.path,
            ]
        )
        model.plainDraft = "Buy milk @e"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        return model
    }

    private func keyEvent(keyCode: UInt16, characters: String = "") -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        )!
    }

    private func selectMovieRouteRow(in model: CapturePanelModel) throws {
        let candidates = try XCTUnwrap(model.completionResponse?.candidates)
        model.selectedCompletionIndex = try XCTUnwrap(
            candidates.firstIndex(where: { $0.route == "movies/" })
        )
    }

    private func assertMovieRouteAccepted(
        by model: CapturePanelModel,
        recordPath: URL
    ) async {
        XCTAssertEqual(model.plainDraft, "Buy milk @movies/ ")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 18)
        await waitUntil { self.recordLog(recordPath).contains("--next-missing-field") }
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(recordPath)).isEmpty)
    }

    private func recordLog(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @MainActor () -> Bool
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

    private func recordURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func makeHostedTextView(_ text: String) -> (NSTextView, NSPanel) {
        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 80),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        let textView = NSTextView(frame: .zero)
        textView.isEditable = true
        textView.allowsUndo = true
        textView.string = text
        window.contentView?.addSubview(textView)
        window.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        return (textView, window)
    }

    private func mutationCaptureCalls(in log: String) -> [String] {
        log.split(separator: "\n").map(String.init).filter { line in
            line.hasPrefix("argv=capture --") && !line.contains("--dry-run")
        }
    }

    func testTabAcceptsBobSuggestionAndRunsItsNextMissingContinuation() async {
        let logURL = recordURL()
        let model = makeModel(
            parseFixture: "record-parse-incomplete.json",
            completionFixture: "record-complete-next-missing-first.json",
            draft: incompleteDraft,
            recordPath: logURL
        )

        await waitUntil { model.recordCompletionListVisible }
        XCTAssertTrue(model.recordCardActive)
        XCTAssertEqual(model.selectedCompletionIndex, 0)

        model.recordTab()

        XCTAssertEqual(model.plainDraft, "Ramen Nagi @eat/\n- status:: to_try")
        await waitUntil { self.recordLog(logURL).contains("--next-missing-field") }
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
    }

    func testChoiceWellSelectionKeepsBobReplacementAndDescription() async throws {
        let logURL = recordURL()
        let draft = "Ramen Nagi @eat/\n- section:: "
        let model = makeModel(
            parseFixture: "record-parse-choice-caret.json",
            completionFixture: "record-complete-choice-outline-caret.json",
            draft: draft,
            recordPath: logURL
        )

        await waitUntil {
            model.recordCompletionListVisible
                && model.completionResponse?.record?.field == "section"
        }
        XCTAssertEqual(model.recordChoiceWellCandidates.count, 3)
        XCTAssertEqual(model.selectedCompletionIndex, 0)

        model.selectNextCompletion()
        let selected = try XCTUnwrap(model.selectedCompletion)
        XCTAssertEqual(selected.display, "🧠 Memory")
        XCTAssertEqual(selected.description, "How agents preserve useful project context.")
        XCTAssertEqual(selected.depth, 1)
        XCTAssertTrue(model.acceptSelectedCompletion())

        XCTAssertEqual(model.plainDraft, draft + "memory")
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
    }

    func testCaretInEmptyOptionalFieldShowsItsValueList() async throws {
        let logURL = recordURL()
        let draft = completeDraft + "\n- visited:: "
        let model = makeModel(
            parseFixture: "record-parse-optional-caret.json",
            completionFixture: "record-complete-optional-caret.json",
            draft: draft,
            recordPath: logURL
        )

        await waitUntil {
            model.recordCompletionListVisible
                && model.completionResponse?.record?.field == "visited"
        }
        let presentation = try XCTUnwrap(model.recordPresentation)
        XCTAssertEqual(presentation.activeFieldKey, "visited")
        XCTAssertTrue(presentation.isMoreExpanded)
        XCTAssertFalse(presentation.showsMore)
        XCTAssertEqual(presentation.displayedRows, presentation.rows)
        XCTAssertEqual(presentation.displayedRows.filter { $0.key == "visited" }.count, 1)

        // Collapsing cannot hide the field that owns the live value list.
        model.setRecordMoreExpanded(false)
        XCTAssertTrue(model.recordPresentation?.isMoreExpanded == true)
        XCTAssertFalse(model.recordPresentation?.showsMore == true)

        let response = try XCTUnwrap(model.completionResponse)
        XCTAssertEqual(response.context, "record_value")
        XCTAssertEqual(response.cursor, draft.utf8.count)
        let index = try XCTUnwrap(
            response.candidates.firstIndex(where: { $0.disabledReason == nil }))
        model.selectedCompletionIndex = index
        let value = try XCTUnwrap(response.candidates[index].recordValue)
        XCTAssertFalse(value.isEmpty)

        model.recordTab()

        XCTAssertEqual(model.plainDraft, draft + value)
        XCTAssertFalse(model.isSubmitting)
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
    }

    func testFieldListSurfacesDescriptions() async throws {
        let logURL = recordURL()
        let model = makeModel(
            parseFixture: "record-parse-field.json",
            completionFixture: "record-complete-field.json",
            draft: "Ramen Nagi @eat/\n- ",
            recordPath: logURL
        )

        await waitUntil {
            model.recordCompletionListVisible
                && model.completionContextForShell == "record_field"
        }
        XCTAssertTrue(model.recordFieldListHasDescriptions)
        let status = try XCTUnwrap(
            model.completionResponse?.candidates.first { $0.key == "status" })
        XCTAssertEqual(
            status.description, "Choose whether this place is a plan or one we enjoyed.")
        let visibility = try XCTUnwrap(
            model.completionResponse?.candidates.first { $0.key == "visibility" })
        XCTAssertNil(visibility.description)
    }

    func testValueFixturesKeepNonChoiceFieldRulesIncludingNoMatch() throws {
        let cases = [
            (
                "record-complete-value-url.json",
                "url",
                "url",
                "The restaurant's own site or menu page, else a maps or search link."
            ),
            (
                "record-complete-value-number.json",
                "rating",
                "number",
                "Our rating from one to five, using the same scale each time."
            ),
            (
                "record-complete-value-text-plain.json",
                "occasion",
                "text",
                "The reason we came, in the spelling we use for repeat visits."
            ),
            (
                "record-complete-value-suggest-nomatch.json",
                "location",
                "text",
                "The town it's in, reusing an earlier spelling so places group together."
            ),
        ]

        for (fixture, key, kind, expectedRule) in cases {
            let response = try decodeRecordComplete(fixture)
            XCTAssertEqual(response.context, "record_value", fixture)
            XCTAssertEqual(response.record?.field, key, fixture)
            XCTAssertEqual(response.record?.fieldDescription, expectedRule, fixture)
            if fixture == "record-complete-value-suggest-nomatch.json" {
                XCTAssertTrue(response.candidates.isEmpty)
            } else {
                let emptyInsert = try XCTUnwrap(response.candidates.first, fixture)
                XCTAssertEqual(emptyInsert.recordValue, "", fixture)
                XCTAssertFalse(RecordCardValueCandidate.isVisible(emptyInsert), fixture)
            }

            let field = CaptureRecordField(
                key: key,
                label: key.capitalized,
                kind: kind,
                state: "missing"
            )
            let record = CaptureRecord(
                recordType: "restaurant",
                dir: "eat",
                fields: [field]
            )
            let model = CapturePanelModel()
            model.installRecordCardForPreviews(
                presentation: CaptureRecordPresentation(record: record, activeFieldKey: key),
                completion: response
            )
            XCTAssertEqual(model.recordFieldRuleDescription, expectedRule, fixture)
        }
    }

    func testHostedDescribedFieldListKeyboardNavigationAndAcceptance() async throws {
        let draft = "Ramen Nagi @eat/\n- "
        for (keyCode, characters) in [(UInt16(48), "\t"), (UInt16(36), "\r")] {
            let logURL = recordURL()
            // The assist dispatch follows the draft, so accepting `status` gets
            // Bob's status value list instead of replaying the field list.
            let model = makeAssistModel(draft: draft, recordPath: logURL)
            let controller = CapturePanelController(model: model)
            let panel = controller.makePanelIfNeeded()
            let textView = NSTextView()
            textView.isEditable = true
            textView.allowsUndo = true
            textView.string = draft
            panel.contentView = textView
            XCTAssertTrue(panel.makeFirstResponder(textView))
            textView.setSelectedRange(NSRange(location: (draft as NSString).length, length: 0))

            await waitUntil {
                model.recordCompletionListVisible
                    && model.completionResponse?.context == "record_field"
            }
            let response = try XCTUnwrap(model.completionResponse)
            XCTAssertEqual(response.candidates.count, 10)
            XCTAssertTrue(
                response.candidates.allSatisfy {
                    !($0.description ?? "").isEmpty || $0.key == "visibility"
                }
            )
            let candidate = try XCTUnwrap(response.candidates.first)
            XCTAssertEqual(candidate.key, "status")
            let continuation = try XCTUnwrap(candidate.recordContinuation)
            let rowHeight = RecordCardHeightPolicy(
                rowCount: response.candidates.count,
                showsMoreControl: false,
                displayScale: 1,
                fieldHasDescriptions: true
            ).listViewportHeight
            XCTAssertEqual(rowHeight, 384)
            XCTAssertEqual(model.selectedCompletionIndex, 0)

            XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 125, characters: "↓")))
            XCTAssertEqual(model.selectedCompletionIndex, 1)
            XCTAssertEqual(
                RecordCardHeightPolicy(
                    rowCount: response.candidates.count,
                    showsMoreControl: false,
                    displayScale: 1,
                    fieldHasDescriptions: true
                ).listViewportHeight,
                rowHeight
            )
            XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 126, characters: "↑")))
            XCTAssertEqual(model.selectedCompletionIndex, 0)
            XCTAssertEqual(
                RecordCardHeightPolicy(
                    rowCount: response.candidates.count,
                    showsMoreControl: false,
                    displayScale: 1,
                    fieldHasDescriptions: true
                ).listViewportHeight,
                rowHeight
            )

            XCTAssertNil(
                controller.routeKeyDown(keyEvent(keyCode: keyCode, characters: characters))
            )
            XCTAssertEqual(model.plainDraft, draft + candidate.replacement)
            XCTAssertEqual(textView.string, draft + candidate.replacement)
            await waitUntil {
                self.recordLog(logURL).contains("--cursor \(continuation.cursor)")
                    && model.completionResponse?.context == "record_value"
                    && model.completionResponse?.record?.field == "status"
            }
            XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
            panel.close()
        }
    }

    func testNonChoiceRuleSurvivesEmptyCandidates() throws {
        let parse = try decodeRecordParse("record-parse-optional-caret.json")
        let presentation = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: parse, cursor: parse.input.utf8.count)
        )
        XCTAssertEqual(presentation.activeFieldKey, "visited")

        let full = try decodeRecordComplete("record-complete-optional-caret.json")
        let fullModel = CapturePanelModel()
        fullModel.installRecordCardForPreviews(
            presentation: presentation,
            parse: parse,
            completion: full
        )
        XCTAssertEqual(
            fullModel.recordFieldRuleDescription,
            "The most recent day we ate here; move it forward after each visit.")

        let filtered = try decodeRecordComplete(
            "record-complete-optional-caret.json",
            emptyCandidates: true
        )
        XCTAssertTrue(filtered.candidates.isEmpty)
        let filteredModel = CapturePanelModel()
        filteredModel.installRecordCardForPreviews(
            presentation: presentation,
            parse: parse,
            completion: filtered
        )
        XCTAssertEqual(
            filteredModel.recordFieldRuleDescription,
            "The most recent day we ate here; move it forward after each visit.")
    }

    func testChoiceFieldKeepsRuleOutOfNonChoiceSlot() throws {
        let parse = try decodeRecordParse("record-parse-incomplete.json")
        let presentation = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: parse, cursor: parse.input.utf8.count)
        )
        let completion = try decodeRecordComplete("record-complete-next-missing-first.json")
        XCTAssertEqual(completion.record?.field, "status")
        let model = CapturePanelModel()
        model.installRecordCardForPreviews(
            presentation: presentation,
            parse: parse,
            completion: completion
        )
        // A choices field keeps its rule in the choice well, never in the
        // non-choice rule slot, even though Bob describes the field.
        XCTAssertNil(model.recordFieldRuleDescription)
    }

    func testNamedFieldEditUsesBobsExactTextWithoutSubmitting() async {
        let logURL = recordURL()
        let (textView, window) = makeHostedTextView(incompleteDraft)
        defer { window.close() }
        let model = makeModel(
            parseFixture: "record-parse-incomplete.json",
            completionFixture: "record-complete-named-status.json",
            draft: incompleteDraft,
            recordPath: logURL
        )
        model.applyNativeRewriteEdit = { edit in
            CapturePanelController.applyNativeRewriteToDraftEditor(
                edit,
                panel: window,
                cachedEditor: textView
            )
        }

        await waitUntil { model.recordAssistAvailable }
        XCTAssertTrue(model.requestRecordField("status"))
        await waitUntil { model.recordEditAvailable }
        XCTAssertTrue(recordLog(logURL).contains("--record-field status"))

        XCTAssertTrue(model.editRecordField())
        XCTAssertEqual(model.plainDraft, "Ramen Nagi @eat/\n- status:: ")
        XCTAssertEqual(textView.string, "Ramen Nagi @eat/\n- status:: ")
        XCTAssertFalse(model.isSubmitting)
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
        XCTAssertTrue(textView.undoManager?.canUndo ?? false)
        textView.undoManager?.undo()
        XCTAssertEqual(textView.string, incompleteDraft)
        textView.undoManager?.redo()
        XCTAssertEqual(textView.string, "Ramen Nagi @eat/\n- status:: ")
    }

    func testReturnBlocksOnLaterIncompleteRecordInMixedDraft() async {
        let logURL = recordURL()
        let draft =
            "Ramen Nagi @eat/\n- status:: liked\n- category:: Ramen\n- location:: Clark\n\nRamen Nagi @eat/"
        let model = makeModel(
            parseFixture: "record-parse-mixed-incomplete.json",
            completionFixture: "record-complete-empty-value.json",
            draft: draft,
            recordPath: logURL
        )

        await waitUntil { model.recordAssistAvailable }
        model.recordReturn()
        await waitUntil { self.recordLog(logURL).contains("--record-field status") }
        await waitUntil {
            model.recordPresentation?.footerHint.contains("Needs Status") == true
        }

        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
    }

    func testRestoringCanceledRecordDraftIsInformationalStatus() throws {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        let entry = try XCTUnwrap(stash.push("Ramen Nagi @eat/"))
        model.presentStashPicker()

        model.restoreStashEntry(id: entry.id)

        XCTAssertEqual(model.statusText, "Restored canceled draft")
        XCTAssertFalse(model.statusIsRefusal)
    }

    func testReturnOnMissingStatusRefusesThenInformationalStatusClearsTheFlag() async {
        let logURL = recordURL()
        // Return also asks Bob to read the draft again, and that parse resets
        // the refusal. A slow Bob leaves it up long enough for the poll to see.
        let model = makeModel(
            parseFixture: "record-parse-incomplete.json",
            completionFixture: "record-complete-empty-value.json",
            draft: incompleteDraft,
            recordPath: logURL,
            bobDelay: "0.5"
        )

        await waitUntil { model.recordAssistAvailable }
        model.recordReturn()
        await waitUntil { model.statusText == "Needs Status" }

        XCTAssertTrue(model.statusIsRefusal)
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)

        model.statusText = "Inserted ✅ Watched"
        XCTAssertEqual(model.statusText, "Inserted ✅ Watched")
        XCTAssertFalse(model.statusIsRefusal)
    }

    func testValidRecordReturnRunsOneAggregateCapture() async {
        let logURL = recordURL()
        let model = makeModel(
            parseFixture: "record-parse-complete.json",
            completionFixture: "record-complete-empty-value.json",
            draft: completeDraft,
            recordPath: logURL
        )

        await waitUntil { model.recordAssistAvailable }
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)

        model.recordReturn()

        await waitUntil { model.lastSuccess != nil }
        let calls = mutationCaptureCalls(in: recordLog(logURL))
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(model.plainDraft, "")
    }

    func testLateNamedResponseCannotReopenDismissedRecordCard() async {
        let logURL = recordURL()
        let model = makeModel(
            parseFixture: "record-parse-incomplete.json",
            completionFixture: "record-complete-named-status.json",
            draft: incompleteDraft,
            recordPath: logURL,
            completionDelay: "0.2"
        )

        await waitUntil { model.recordCompletionListVisible }
        XCTAssertTrue(model.requestRecordField("status"))
        model.dismissRecordCard()
        try? await Task.sleep(nanoseconds: 450_000_000)

        XCTAssertFalse(model.recordCardActive)
        XCTAssertFalse(model.completionVisible)
        XCTAssertEqual(model.plainDraft, incompleteDraft)
    }

    func testMoreDisclosureRevealsHiddenOptionalFieldsWithoutSubmitting() async throws {
        let logURL = recordURL()
        let model = makeModel(
            parseFixture: "record-parse-incomplete.json",
            completionFixture: "record-complete-next-missing-first.json",
            draft: incompleteDraft,
            recordPath: logURL
        )

        await waitUntil { model.recordAssistAvailable }
        let before = try XCTUnwrap(model.recordPresentation)
        XCTAssertTrue(before.hiddenOptionalRows.contains(where: { $0.key == "url" }))
        XCTAssertFalse(before.displayedRows.contains(where: { $0.key == "url" }))
        XCTAssertEqual(
            before.moreLabel,
            "More (section, visibility, occasion, rating, visited, url)"
        )

        model.setRecordMoreExpanded(true)
        let expanded = try XCTUnwrap(model.recordPresentation)
        XCTAssertTrue(expanded.showsMore)
        XCTAssertTrue(expanded.displayedRows.contains(where: { $0.key == "url" }))
        XCTAssertTrue(expanded.displayedRows.contains(where: { $0.key == "visited" }))
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)

        model.setRecordMoreExpanded(false)
        let collapsed = try XCTUnwrap(model.recordPresentation)
        XCTAssertFalse(collapsed.showsMore)
        XCTAssertFalse(collapsed.displayedRows.contains(where: { $0.key == "url" }))
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
    }

    private func makeAssistModel(draft: String, recordPath: URL) -> CapturePanelModel {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_ASSIST": "1",
                "FAKE_BOB_RECORD_PATH": recordPath.path,
            ]
        )
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        return model
    }

    func testAssistChainAcceptsStatusCategoryLocationThenSubmitsOnce() async throws {
        let logURL = recordURL()
        let model = makeAssistModel(draft: incompleteDraft, recordPath: logURL)

        await waitUntil { model.recordShowsGenericCompletionFallback }
        XCTAssertFalse(model.recordCompletionListVisible)
        XCTAssertEqual(model.plainDraft, incompleteDraft)

        model.recordTab()
        await waitUntil {
            model.recordCompletionListVisible
                && model.completionResponse?.record?.field == "status"
        }
        XCTAssertEqual(model.plainDraft, incompleteDraft)
        XCTAssertFalse(model.plainDraft.contains("burger_joint"))

        let statusIndex = try XCTUnwrap(
            model.completionResponse?.candidates.firstIndex {
                $0.recordValue == "liked"
            }
        )
        model.selectedCompletionIndex = statusIndex
        XCTAssertEqual(model.selectedCompletion?.recordValue, "liked")
        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "Ramen Nagi @eat/\n- status:: liked")

        await waitUntil {
            model.recordCompletionListVisible
                && model.completionResponse?.record?.field == "category"
        }
        let categoryIndex = try XCTUnwrap(
            model.completionResponse?.candidates.firstIndex {
                $0.recordValue == "Ramen"
            }
        )
        model.selectedCompletionIndex = categoryIndex
        XCTAssertEqual(model.selectedCompletion?.recordValue, "Ramen")
        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(
            model.plainDraft,
            "Ramen Nagi @eat/\n- status:: liked\n- category:: Ramen"
        )

        await waitUntil {
            model.recordCompletionListVisible
                && model.completionResponse?.record?.field == "location"
        }
        XCTAssertEqual(model.selectedCompletion?.recordValue, "Clark")
        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, completeDraft)

        await waitUntil {
            model.latestParse?.record?.missing.isEmpty == true
                && !model.recordCompletionListVisible
        }
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)

        model.recordReturn()
        await waitUntil { model.lastSuccess != nil }
        XCTAssertEqual(mutationCaptureCalls(in: recordLog(logURL)).count, 1)
        XCTAssertEqual(model.plainDraft, "")
    }

    func testFieldNameMenuAcceptsBobsInsertionAndShiftTabStaysAtFirstMissing() async {
        let logURL = recordURL()
        let fieldDraft = "Ramen Nagi @eat/\n- "
        let model = makeAssistModel(draft: fieldDraft, recordPath: logURL)

        // Bob advertises the fresh dash through `needs: ["record_field"]`;
        // the ordinary-edit path must request completion from that need.
        await waitUntil { model.latestParse != nil }
        XCTAssertTrue(model.latestParse?.needs.contains("record_field") == true)
        await waitUntil {
            model.recordCompletionListVisible
                && model.completionResponse?.context == "record_field"
        }
        XCTAssertEqual(model.selectedCompletionIndex, 0)
        XCTAssertEqual(model.selectedCompletion?.key, "status")
        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "Ramen Nagi @eat/\n- status:: ")
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)

        await waitUntil { model.recordAssistAvailable }
        model.recordShiftTab()
        await waitUntil {
            model.completionResponse?.record?.field == "status"
                || model.recordCompletionListVisible
        }
        XCTAssertTrue(model.plainDraft.hasPrefix("Ramen Nagi @eat/"))
        XCTAssertFalse(model.plainDraft.contains("@eat/burger_joint"))
    }

    func testCaretRevisitInsideTypedValueRequestsCompletion() async {
        let logURL = recordURL()
        let model = makeAssistModel(draft: completeDraft, recordPath: logURL)
        // The completed draft reports no needs, so only the caret sitting
        // inside the typed `location` value span may request completion.
        XCTAssertEqual(model.plainDraft, completeDraft)
        XCTAssertEqual(completeDraft.utf8.count, 71)
        await waitUntil { self.recordLog(logURL).contains("capture-complete") }
        XCTAssertTrue(self.recordLog(logURL).contains("capture-complete"))
    }

    func testSevenValueSuggestionsKeepTheSelectedRowVisibleAndAccepted() async throws {
        let logURL = recordURL()
        let draft = "Ramen Nagi @eat/\n- status:: liked\n- category:: "
        let model = makeAssistModel(draft: draft, recordPath: logURL)

        await waitUntil {
            model.recordCompletionListVisible
                && (model.completionResponse?.candidates.count ?? 0) >= 7
        }
        XCTAssertEqual(model.completionResponse?.record?.field, "category")
        let candidates = try XCTUnwrap(model.completionResponse?.candidates)
        let lastIndex = candidates.count - 1
        let overflow = candidates[lastIndex]
        for _ in 0..<lastIndex {
            model.selectNextCompletion()
        }
        XCTAssertEqual(model.selectedCompletionIndex, lastIndex)
        XCTAssertEqual(model.selectedCompletion?.recordValue, overflow.recordValue)
        XCTAssertEqual(model.selectedCompletion?.display, overflow.display)
        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(
            model.plainDraft,
            "Ramen Nagi @eat/\n- status:: liked\n- category:: \(overflow.replacement)"
        )
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
    }

    func testCreateRouteTargetFallbackTabKeepsCreateIntentAndReturnUpdates() async {
        let logURL = recordURL()
        let model = makeAssistModel(draft: incompleteDraft, recordPath: logURL)

        await waitUntil { model.recordShowsGenericCompletionFallback }
        XCTAssertTrue(model.completionVisible)
        XCTAssertFalse(model.recordCompletionListVisible)
        XCTAssertEqual(model.completionResponse?.context, "record_target")

        model.recordTab()
        await waitUntil {
            model.recordCompletionListVisible
                && model.completionResponse?.context == "record_value"
        }
        XCTAssertEqual(model.plainDraft, incompleteDraft)
        XCTAssertFalse(model.plainDraft.contains("burger_joint"))
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)

        let acceptURL = recordURL()
        let accepting = makeAssistModel(draft: incompleteDraft, recordPath: acceptURL)
        await waitUntil { accepting.recordShowsGenericCompletionFallback }
        XCTAssertEqual(accepting.selectedCompletion?.title, "Burger Joint")
        XCTAssertTrue(accepting.acceptSelectedCompletion())
        XCTAssertTrue(accepting.plainDraft.contains("@eat/burger_joint"))
        XCTAssertNotEqual(accepting.plainDraft, incompleteDraft)
    }

    func testRecordRefTabAcceptanceAndExactStemReturnSubmitOnce() async throws {
        let plusDraft = "@eat/nagi\n- note +"
        let linkedDraft = "@eat/nagi\n- note +ninja_sushi"
        let returnKey = keyEvent(keyCode: 36, characters: "\r")
        let tabKey = keyEvent(keyCode: 48, characters: "\t")

        let exactURL = recordURL()
        let exact = makeModel(
            parseFixture: "record-parse-record-ref.json",
            completionFixture: "record-complete-record-ref-exact.json",
            draft: linkedDraft,
            recordPath: exactURL
        )
        await waitUntil {
            exact.recordShowsGenericCompletionFallback
                && exact.completionResponse?.context == "record_ref"
                && exact.completionResponse?.candidates.count == 1
        }
        XCTAssertEqual(exact.recordCompletionSurface, .recordRefList)
        XCTAssertNil(exact.selectedCompletionIndex)
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(exactURL)).isEmpty)
        let exactController = CapturePanelController(model: exact)
        XCTAssertEqual(
            CaptureKeyCommandRouter().command(
                for: returnKey,
                context: recordRoutingContext(exact)
            ),
            .recordReturn(openAfterCapture: false)
        )
        XCTAssertNil(exactController.routeKeyDown(returnKey))
        await waitUntil { exact.lastSuccess != nil }
        XCTAssertEqual(mutationCaptureCalls(in: recordLog(exactURL)).count, 1)
        XCTAssertEqual(exact.plainDraft, "")

        let plusURL = recordURL()
        let plus = makeModel(
            parseFixture: "record-parse-record-ref-empty.json",
            completionFixture: "record-complete-record-ref.json",
            draft: plusDraft,
            recordPath: plusURL
        )
        await waitUntil {
            plus.recordShowsGenericCompletionFallback
                && plus.completionResponse?.context == "record_ref"
        }
        XCTAssertEqual(plus.recordCompletionSurface, .recordRefList)
        XCTAssertTrue(plus.recordCompletionSurface.tabAcceptsVisibleList)
        XCTAssertNil(plus.selectedCompletionIndex)
        let ninjaIndex = try XCTUnwrap(
            plus.completionResponse?.candidates.firstIndex(where: { $0.stem == "ninja_sushi" })
        )
        plus.selectedCompletionIndex = ninjaIndex
        XCTAssertEqual(
            CaptureKeyCommandRouter().command(
                for: tabKey,
                context: recordRoutingContext(plus)
            ),
            .recordTab
        )
        let plusController = CapturePanelController(model: plus)
        XCTAssertNil(plusController.routeKeyDown(tabKey))
        await waitUntil {
            plus.plainDraft == linkedDraft && plus.latestParse?.input == linkedDraft
        }
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(plusURL)).isEmpty)
        XCTAssertNil(plus.selectedCompletionIndex)
        XCTAssertEqual(
            CaptureKeyCommandRouter().command(
                for: returnKey,
                context: recordRoutingContext(plus)
            ),
            .recordReturn(openAfterCapture: false)
        )
        XCTAssertNil(plusController.routeKeyDown(returnKey))
        await waitUntil { plus.lastSuccess != nil }
        XCTAssertEqual(mutationCaptureCalls(in: recordLog(plusURL)).count, 1)

        let acceptURL = recordURL()
        let accepting = makeModel(
            parseFixture: "record-parse-record-ref-empty.json",
            completionFixture: "record-complete-record-ref.json",
            draft: plusDraft,
            recordPath: acceptURL
        )
        await waitUntil {
            accepting.recordShowsGenericCompletionFallback
                && accepting.completionResponse?.context == "record_ref"
        }
        let acceptIndex = try XCTUnwrap(
            accepting.completionResponse?.candidates.firstIndex(where: { $0.stem == "ninja_sushi" })
        )
        accepting.selectedCompletionIndex = acceptIndex
        let acceptController = CapturePanelController(model: accepting)
        XCTAssertEqual(
            CaptureKeyCommandRouter().command(
                for: returnKey,
                context: recordRoutingContext(accepting)
            ),
            .acceptCompletion
        )
        XCTAssertNil(acceptController.routeKeyDown(returnKey))
        XCTAssertEqual(accepting.plainDraft, linkedDraft)
        XCTAssertNil(accepting.lastSuccess)
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(acceptURL)).isEmpty)
    }

    private func recordRoutingContext(_ model: CapturePanelModel) -> CaptureKeyRoutingContext {
        CaptureKeyRoutingContext(
            completionVisible: model.completionVisible,
            recordCardActive: model.recordCardActive,
            recordAssistAvailable: model.recordAssistAvailable,
            recordCompletionListVisible: model.recordCompletionListVisible,
            recordEditorListVisible: model.recordEditorListVisible,
            recordShowsGenericCompletionFallback: model.recordShowsGenericCompletionFallback,
            completionHasSelection: model.selectedCompletionIndex != nil
        )
    }

    func testCurrentValueNamedEditKeepsTypedSpellingWithoutSubmitting() async {
        let logURL = recordURL()
        let (textView, window) = makeHostedTextView(completeDraft)
        defer { window.close() }
        let model = makeAssistModel(draft: completeDraft, recordPath: logURL)
        model.applyNativeRewriteEdit = { edit in
            CapturePanelController.applyNativeRewriteToDraftEditor(
                edit,
                panel: window,
                cachedEditor: textView
            )
        }

        await waitUntil { model.recordAssistAvailable }
        XCTAssertTrue(model.requestRecordField("status"))
        await waitUntil { model.recordEditAvailable }
        XCTAssertEqual(model.completionResponse?.record?.edit?.replacement, "liked")
        XCTAssertTrue(model.editRecordField())
        XCTAssertEqual(model.plainDraft, completeDraft)
        XCTAssertEqual(textView.string, completeDraft)
        XCTAssertFalse(model.isSubmitting)
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
    }

    func testRecordNoteLinkReturnInsertsWithoutCapturingAndRestoresCard() async throws {
        for title in ["Ramen Nagi @eat/", "@eat/nagi"] {
            let logURL = recordURL()
            let draft = title + "\n- See the [[d"
            let model = makeAssistModel(draft: draft, recordPath: logURL)
            await waitUntil { model.recordEditorListVisible }
            XCTAssertEqual(model.completionResponse?.context, "wikilink_note")
            XCTAssertTrue(model.recordShowsGenericCompletionFallback)
            XCTAssertFalse(model.recordCompletionListVisible)
            XCTAssertNotNil(model.recordPresentation)
            let response = try XCTUnwrap(model.completionResponse)
            let candidate = try XCTUnwrap(response.candidates.first)
            XCTAssertEqual(candidate.replacement, "dev]]")

            model.recordReturn()

            XCTAssertEqual(model.plainDraft, title + "\n- See the [[dev]]")
            XCTAssertEqual(model.collapsedSelectionUTF8Offset(), candidate.cursorAfter)
            await waitUntil {
                model.recordPresentation != nil && !model.recordEditorListVisible
                    && model.latestParse?.input == model.plainDraft
            }
            XCTAssertTrue(model.recordCardActive)
            XCTAssertFalse(model.isSubmitting)
            XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
        }
    }

    func testRecordNoteLinkTabInsertsWithoutCapturing() async throws {
        for title in ["Ramen Nagi @eat/", "@eat/nagi"] {
            let logURL = recordURL()
            let model = makeAssistModel(draft: title + "\n- See the [[d", recordPath: logURL)
            await waitUntil { model.recordEditorListVisible }
            let command = try XCTUnwrap(
                CaptureKeyCommandRouter().command(
                    for: keyEvent(keyCode: 48),
                    context: CaptureKeyRoutingContext(
                        completionVisible: model.completionVisible,
                        recordCardActive: model.recordCardActive,
                        recordAssistAvailable: model.recordAssistAvailable,
                        recordCompletionListVisible: model.recordCompletionListVisible,
                        recordEditorListVisible: model.recordEditorListVisible,
                        recordShowsGenericCompletionFallback: model
                            .recordShowsGenericCompletionFallback,
                        completionHasSelection: model.selectedCompletionIndex != nil
                    )
                )
            )
            XCTAssertEqual(command, .acceptCompletion)
            XCTAssertTrue(CapturePanelController(model: model).perform(command))
            XCTAssertEqual(model.plainDraft, title + "\n- See the [[dev]]")
            await waitUntil { model.recordPresentation != nil && !model.recordEditorListVisible }
            XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
        }
    }

    func testRecordNoteListKeepsItsSlotWhileAnalysisRestarts() async {
        for title in ["Ramen Nagi @eat/", "@eat/nagi"] {
            let logURL = recordURL()
            let model = makeAssistModel(draft: title + "\n- See the [[d", recordPath: logURL)
            await waitUntil { model.recordEditorListVisible }
            model.plainDraft += "e"
            model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
            XCTAssertNil(model.recordPresentation)
            XCTAssertTrue(model.recordCardActive)
            XCTAssertTrue(model.completionVisible)
            XCTAssertTrue(model.recordEditorListVisible)
            XCTAssertTrue(model.recordShowsGenericCompletionFallback)
            await waitUntil {
                model.completionResponse?.cursor == model.plainDraft.utf8.count
                    && model.recordPresentation != nil
            }
            XCTAssertTrue(model.recordEditorListVisible)
            XCTAssertEqual(model.completionResponse?.context, "wikilink_note")
            XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
        }
    }

    func testRecordNoteLinkEscapeRestoresCardThenDismissesIt() async {
        for title in ["Ramen Nagi @eat/", "@eat/nagi"] {
            let logURL = recordURL()
            let draft = title + "\n- See the [[d"
            let model = makeAssistModel(draft: draft, recordPath: logURL)
            await waitUntil { model.recordEditorListVisible }
            let controller = CapturePanelController(model: model)
            XCTAssertTrue(controller.perform(.escape))
            XCTAssertFalse(model.recordEditorListVisible)
            XCTAssertFalse(model.recordShowsGenericCompletionFallback)
            XCTAssertNotNil(model.recordPresentation)
            XCTAssertTrue(controller.perform(.escape))
            XCTAssertFalse(model.recordCardActive)
            XCTAssertEqual(model.plainDraft, draft)
            XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
        }
    }

    func testRecordTaskPickerYieldsToChipThenRestoresCard() async {
        for title in ["Ramen Nagi @eat/", "@eat/nagi"] {
            let logURL = recordURL()
            let draft = title + "\n- See the (("
            let model = makeAssistModel(draft: draft, recordPath: logURL)
            await waitUntil { model.pickerVisible }
            // The picker owns Bob's `((` reply and dismisses the inline list,
            // so `completionResponse` is never published for it.
            XCTAssertEqual(
                model.latestCompletionResponseForTesting?.context,
                "wikilink_task",
                "Bob process calls: \(recordLog(logURL))"
            )
            XCTAssertTrue(model.pickerSourceIsWikilinkTask)
            XCTAssertTrue(model.recordCardYieldsToEditorAssist)
            XCTAssertFalse(model.recordShowsGenericCompletionFallback)
            XCTAssertFalse(model.recordEditorListVisible)
            XCTAssertNotNil(model.recordPresentation)
            let controller = CapturePanelController(model: model)
            XCTAssertTrue(controller.perform(.escapePicker))
            XCTAssertFalse(model.pickerVisible)
            XCTAssertTrue(model.pickerChipVisible)
            XCTAssertTrue(model.recordCardYieldsToEditorAssist)
            // Tab reopens the chip without entering the record's fields.
            XCTAssertTrue(controller.perform(.openPickerFromChip))
            XCTAssertTrue(model.pickerVisible)
            model.cancelPicker()
            XCTAssertTrue(controller.perform(.escape))
            XCTAssertFalse(model.pickerChipVisible)
            XCTAssertFalse(model.recordCardYieldsToEditorAssist)
            XCTAssertNotNil(model.recordPresentation)
            XCTAssertTrue(model.recordCardActive)
            XCTAssertEqual(model.plainDraft, draft)
            XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
        }
    }

    func testRecordTaskPickerShowsAddBlockIDAndCancelsBackToPicker() async throws {
        for title in ["Ramen Nagi @eat/", "@eat/nagi"] {
            let logURL = recordURL()
            let draft = title + "\n- See the (("
            let model = makeAssistModel(draft: draft, recordPath: logURL)
            await waitUntil { model.pickerVisible }
            // The picker owns Bob's `((` reply and dismisses the inline list,
            // so `completionResponse` is never published for it.
            XCTAssertEqual(
                model.latestCompletionResponseForTesting?.context,
                "wikilink_task",
                "Bob process calls: \(recordLog(logURL))"
            )
            await model.waitForPickerPresentationForTests()
            let candidate = try XCTUnwrap(
                model.picker?.candidates.first(where: { $0.requiresBlockID })
            )
            let path = try XCTUnwrap(candidate.notePath)
            let ref = try XCTUnwrap(candidate.taskRef)
            model.acceptPickerRow(id: "\(path)|\(ref)", submitAfterInsert: false)
            XCTAssertTrue(model.taskIDPromptVisible)
            XCTAssertTrue(model.recordCardYieldsToEditorAssist)
            XCTAssertFalse(model.pickerVisible)
            XCTAssertFalse(model.recordShowsGenericCompletionFallback)
            model.cancelTaskIDPrompt()
            XCTAssertFalse(model.taskIDPromptVisible)
            XCTAssertTrue(model.pickerVisible)
            model.cancelPicker()
            model.dismissPickerChip()
            XCTAssertFalse(model.recordCardYieldsToEditorAssist)
            XCTAssertNotNil(model.recordPresentation)
            XCTAssertEqual(model.plainDraft, draft)
            XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
        }
    }

    func testEscapeDismissesCompletionThenRecordCard() async {
        let logURL = recordURL()
        let model = makeAssistModel(draft: incompleteDraft, recordPath: logURL)

        await waitUntil { model.recordShowsGenericCompletionFallback }
        XCTAssertTrue(model.completionVisible)
        XCTAssertTrue(model.recordCardActive)

        model.dismissCompletion()
        XCTAssertFalse(model.completionVisible)
        XCTAssertFalse(model.recordShowsGenericCompletionFallback)
        XCTAssertTrue(model.recordCardActive)
        XCTAssertEqual(model.plainDraft, incompleteDraft)

        model.dismissRecordCard()
        XCTAssertFalse(model.recordCardActive)
        XCTAssertEqual(model.plainDraft, incompleteDraft)
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
    }

    func testOldBobWithoutAssistVersionLeavesTheRecordCardInactive() async {
        let logURL = recordURL()
        let model = makeModel(
            parseFixture: "record-parse-old-bob.json",
            completionFixture: "record-complete-old-bob.json",
            draft: incompleteDraft,
            recordPath: logURL
        )

        await waitUntil { model.latestParse != nil }
        XCTAssertFalse(model.recordAssistAvailable)
        XCTAssertFalse(model.recordCardActive)
        XCTAssertFalse(model.recordCompletionListVisible)
        XCTAssertFalse(model.recordShowsGenericCompletionFallback)
    }

    func testRecordRouteRowAcceptsThroughReturn() async throws {
        let logURL = recordURL()
        let model = makeRouteModel(recordPath: logURL)

        await waitUntil { model.completionVisible }
        XCTAssertEqual(model.completionResponse?.context, "route")
        XCTAssertTrue(
            model.completionResponse?.candidates.contains(where: { $0.kind == "record" }) == true
        )
        XCTAssertFalse(model.recordShowsGenericCompletionFallback)
        XCTAssertFalse(model.recordCompletionListVisible)

        try selectMovieRouteRow(in: model)
        let router = CaptureKeyCommandRouter()
        let command = try XCTUnwrap(
            router.command(
                for: keyEvent(keyCode: 36, characters: "\r"),
                context: CaptureKeyRoutingContext(
                    completionVisible: model.completionVisible,
                    completionHasSelection: model.selectedCompletionIndex != nil
                )
            )
        )
        XCTAssertEqual(command, .acceptCompletion)
        XCTAssertTrue(CapturePanelController(model: model).perform(command))
        await assertMovieRouteAccepted(by: model, recordPath: logURL)
    }

    func testRecordRouteRowAcceptsThroughTab() async throws {
        let logURL = recordURL()
        let model = makeRouteModel(recordPath: logURL)

        await waitUntil { model.completionVisible }
        try selectMovieRouteRow(in: model)
        let command = try XCTUnwrap(
            CaptureKeyCommandRouter().command(
                for: keyEvent(keyCode: 48, characters: "\t"),
                context: CaptureKeyRoutingContext(
                    completionVisible: model.completionVisible,
                    completionHasSelection: model.selectedCompletionIndex != nil
                )
            )
        )
        XCTAssertEqual(command, .acceptCompletion)
        XCTAssertTrue(CapturePanelController(model: model).perform(command))
        await assertMovieRouteAccepted(by: model, recordPath: logURL)
    }

    func testRecordRouteRowAcceptsThroughClick() async throws {
        let logURL = recordURL()
        let model = makeRouteModel(recordPath: logURL)

        await waitUntil { model.completionVisible }
        try selectMovieRouteRow(in: model)

        // CaptureCompletionListView's tap handler selects the row and calls
        // acceptSelectedCompletion directly.
        XCTAssertTrue(model.acceptSelectedCompletion())
        await assertMovieRouteAccepted(by: model, recordPath: logURL)
    }

    func testOrdinaryRouteRowKeepsGenericAcceptance() async throws {
        let logURL = recordURL()
        let model = makeRouteModel(recordPath: logURL)

        await waitUntil { model.completionVisible }
        let candidates = try XCTUnwrap(model.completionResponse?.candidates)
        let ordinaryIndex = try XCTUnwrap(candidates.firstIndex(where: { $0.kind == "area" }))
        let ordinaryCandidate = candidates[ordinaryIndex]
        model.selectedCompletionIndex = ordinaryIndex

        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "Buy milk @\(ordinaryCandidate.replacement)")
        XCTAssertFalse(model.recordCardActive)
        XCTAssertFalse(recordLog(logURL).contains("--next-missing-field"))
    }

    private func decodeRecordParse(_ name: String) throws -> CaptureParseResponse {
        try JSONDecoder().decode(
            CaptureParseResponse.self,
            from: Data(contentsOf: recordFixtureURL(name))
        )
    }

    private func decodeRecordComplete(
        _ name: String,
        emptyCandidates: Bool = false
    ) throws -> CaptureCompletionResponse {
        let data = try Data(contentsOf: recordFixtureURL(name))
        guard emptyCandidates else {
            return try JSONDecoder().decode(CaptureCompletionResponse.self, from: data)
        }
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        object["candidates"] = []
        return try JSONDecoder().decode(
            CaptureCompletionResponse.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
    }

    private func recordFixtureURL(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
            .appendingPathComponent(name)
    }
}
