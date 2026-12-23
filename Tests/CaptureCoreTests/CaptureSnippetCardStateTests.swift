import Foundation
import XCTest

@testable import CaptureCore

/// The New snippet card's tables, driven by real snipstop catalogs and replies.
final class CaptureSnippetCardStateTests: XCTestCase {
    private typealias Fixtures = SnippetAuthoringFixtures
    private typealias State = CaptureSnippetCardState

    private struct NoAnswer: Error {}

    private func card(
        _ trigger: String = "",
        _ text: String = "",
        selection: String = "",
        isInRecipe: Bool = false,
        catalog: CaptureSnippetCardCatalog? = nil
    ) throws -> State {
        var state = State(
            origin: .editor(selection: NSRange(location: 3, length: 5)),
            selection: selection, isInRecipe: isInRecipe,
            catalog: try catalog ?? Fixtures.catalog())
        state.setTrigger(trigger)
        if !text.isEmpty {
            state.setText(text)
        }
        return state
    }

    /// Answers the check the card asks for with a recorded reply.
    @discardableResult
    private func check(
        _ state: inout State, _ fixture: String, line: UInt = #line
    ) throws -> State.Effect {
        let request = try XCTUnwrap(state.checkRequest, line: line)
        return state.finishCheck(request, .success(try Fixtures.reply(fixture)))
    }

    /// A card whose check has settled.
    private func checked(
        _ trigger: String, _ text: String, _ fixture: String, isInRecipe: Bool = false
    ) throws -> State {
        var state = try card(trigger, text, isInRecipe: isInRecipe)
        try check(&state, fixture)
        XCTAssertNil(state.checkRequest, "A settled check is not asked again")
        return state
    }

    private func assertStatus(
        _ state: State,
        _ symbol: CaptureSnippetCardStatus.Symbol,
        _ sentence: String,
        _ returnKey: CaptureSnippetCardStatus.ReturnKey,
        line: UInt = #line
    ) {
        XCTAssertEqual(state.status.sentence, sentence, line: line)
        XCTAssertEqual(state.status.symbol, symbol, line: line)
        XCTAssertEqual(state.status.returnKey, returnKey, line: line)
    }

    private func footer(_ state: State) -> String {
        state.footerKeys.map { "\($0.key) \($0.label)" }.joined(separator: " · ")
    }

    /// A card whose save has started.
    private func saving(_ trigger: String = "late", _ text: String = "text") throws -> State {
        var state = try card(trigger, text)
        guard case .save = state.pressReturn() else {
            throw NoAnswer()
        }
        return state
    }

    // MARK: - The status table, in its order

    func testSnipstopMustBeAbleToSave() throws {
        let old = CaptureSnippetCardCatalog(
            capture: SnipstopCatalogSnapshot(
                entries: [], tabMode: .all, revision: "sha256:old", source: .snipstop),
            sase: .emptySaseScope, isLoading: true)
        let missing = CaptureSnippetCardCatalog(capture: .fallback, sase: .emptySaseScope)
        for catalog in [old, missing] {
            var state = try card("cpan", "text", catalog: catalog)
            assertStatus(state, .attention, "Update snipstop to save snippets", .blocked)
            XCTAssertEqual(state.pressReturn(), .none)
            XCTAssertNil(state.checkRequest)
            XCTAssertEqual(footer(state), "esc cancel")
        }

        var opening = try card(
            "cpan", "text",
            catalog: CaptureSnippetCardCatalog(
                capture: .fallback, sase: .emptySaseScope, isLoading: true))
        assertStatus(opening, .working, "Checking snipstop…", .blocked)
        opening.updateCatalog(try Fixtures.catalog())
        assertStatus(opening, .ready, "cpan ⇥ text", .save)
    }

    func testSavingConsumesReturnAndLocksTheFields() throws {
        var state = try card("cpan", "the capture panel")
        XCTAssertEqual(
            state.pressReturn(),
            .save(
                SnipstopSaveRequest(
                    verb: .add, trigger: "cpan", scope: .global, text: "the capture panel")))
        assertStatus(state, .working, "Saving…", .consumed)
        XCTAssertEqual(footer(state), "")
        XCTAssertEqual(state.pressReturn(), .none)
        state.setTrigger("x")
        state.setText("x")
        state.flipScope()
        XCTAssertEqual(state.pressEscape(), .none)
        XCTAssertEqual(state.pressTab(), .none)
        XCTAssertEqual(state.trigger, "cpan")
        XCTAssertEqual(state.text, "the capture panel")
        XCTAssertEqual(state.scope, .global)
        // The catalog now lists the new snippet. That is not a collision.
        state.updateCatalog(try Fixtures.catalog(afterAdd: true))
        assertStatus(state, .working, "Saving…", .consumed)
    }

    func testFailedSavesSayWhyAndReturnTriesAgain() throws {
        for (fixture, sentence) in [
            ("save-target-edited", "snippets.yml was edited by hand. Nothing was saved."),
            ("save-chezmoi-missing", "chezmoi was not found. Nothing was saved."),
            (
                "save-apply-failed",
                "Saved to the chezmoi source, but not in use yet. Try again to finish."
            ),
            (
                "check-unreadable",
                "snipstop could not read snippets.yml. Nothing was saved."
            ),
        ] {
            var state = try saving()
            XCTAssertEqual(state.finishSave(.success(try Fixtures.reply(fixture))), .none)
            assertStatus(state, .attention, sentence, .retry)
            XCTAssertEqual(footer(state), "↩ try again · ⌃S scope · esc cancel")
            XCTAssertEqual(state.trigger, "late")
            XCTAssertEqual(state.text, "text")
            guard case .save = state.pressReturn() else {
                return XCTFail("Return should try again after \(fixture)")
            }
        }

        var state = try saving()
        _ = state.finishSave(.failure(SnipstopProcessError.timedOut(command: [], seconds: 15)))
        assertStatus(state, .attention, "snipstop took too long to answer", .retry)
        state.setText("other text")
        assertStatus(state, .ready, "late ⇥ other text", .save)
    }

    func testTriggerRules() throws {
        assertStatus(try card(), .prompt, "Type a trigger", .blocked)
        for trigger in ["c-pan", "c pan", "é", "--"] {
            let state = try card(trigger, "text")
            assertStatus(state, .attention, "Use letters, digits, and _", .blocked)
            XCTAssertNil(state.checkRequest)
        }
        assertStatus(try card("C_pan2", "text"), .ready, "C_pan2 ⇥ text", .save)
    }

    /// The warm catalogs and snipstop's check must tell the same story.
    func testTakenTriggersBlockReturnBeforeAndAfterTheCheck() throws {
        let taken = "cout already expands to \"the command output below\""
        for (trigger, fixture, sentence, target) in [
            ("cout", "check-taken", taken, "cout"),
            ("Fu", "check-alias", "Fu is the capital form of fu", "fu"),
            ("bar", "check-capital", "Bar, the capital form of bar, is already taken", "Bar"),
        ] {
            var state = try card(trigger, "text")
            for _ in 0..<2 {
                assertStatus(state, .attention, sentence, .blocked)
                XCTAssertEqual(footer(state), "⌘E edit \(target) · ⌃S scope · esc cancel")
                XCTAssertEqual(state.pressReturn(), .none)
                XCTAssertNil(state.capitalForm)
                if state.checkRequest != nil {
                    try check(&state, fixture)
                }
            }
        }
    }

    func testACollisionOutranksEmptyText() throws {
        var state = try card("cout")
        XCTAssertEqual(state.status.returnKey, .blocked)
        try check(&state, "check-taken-empty-text")
        assertStatus(
            state, .attention, "cout already expands to \"the command output below\"", .blocked)
        // Editing the text keeps what is known about the trigger.
        state.setText("something")
        XCTAssertEqual(state.collision?.canonical, "cout")
        XCTAssertNotNil(state.checkRequest)
    }

    func testAnIdenticalSnippetInUseIsTakenAndAHalfSavedOneIsNot() throws {
        let same = try checked("cout", "the command output below", "check-identical")
        XCTAssertEqual(same.status.returnKey, .blocked)
        let half = try checked("late", "text", "check-half-saved")
        assertStatus(half, .ready, "late ⇥ text", .save)
    }

    func testEmptyTextSendsReturnToTheTextField() throws {
        var state = try card("cpan")
        assertStatus(state, .prompt, "Type or paste the text", .moveToText)
        XCTAssertEqual(footer(state), "↩ text · ⌃S scope · esc cancel")
        XCTAssertEqual(state.pressReturn(), .focus(.text))
        XCTAssertEqual(state.focus, .text)
        // From there Return has nowhere to go, so the footer stops offering it.
        XCTAssertEqual(footer(state), "⌃S scope · esc cancel")
        state.setText(" \n ")
        XCTAssertEqual(state.status.returnKey, .moveToText)
    }

    func testVariablesNeedSase() throws {
        var state = try checked("plan", "the #{project} plan", "check-needs-variable")
        assertStatus(
            state, .attention, "#{project} works only in SASE recipes · ⌃S", .blocked)
        state.flipScope()
        try check(&state, "check-variable-sase")
        assertStatus(state, .ready, "plan ⇥ the #{project} plan", .save)

        // Going back is refused, and Return still does what it did.
        state.flipScope()
        XCTAssertEqual(state.scope, .sase)
        assertStatus(state, .attention, "#{project} works only in SASE recipes", .save)
        state.setText("the plan")
        state.flipScope()
        XCTAssertEqual(state.scope, .global)
        assertStatus(state, .ready, "plan ⇥ the plan", .save)
    }

    func testOtherTextSnipstopCannotStore() throws {
        assertStatus(
            try checked("beads", "see #[bd]", "check-scope-violation"),
            .attention, "#[bd] works only in SASE recipes · ⌃S", .blocked)
        assertStatus(
            try checked("loop", "#[loop]", "check-cycle"), .attention,
            "snipstop cannot save this: snippet 'loop' has a direct cyclic call to 'loop'",
            .blocked)
    }

    func testTooLongIsBlockedAndLongIsNot() throws {
        let limit = 32 * 1024
        var state = try card("cpan", String(repeating: "x", count: limit + 1))
        assertStatus(state, .attention, "Too long for a snippet", .blocked)
        XCTAssertNil(state.checkRequest)
        let long = "Saves, but this is long for a snippet"
        state.setText(String(repeating: "x", count: limit))
        assertStatus(state, .ready, long, .save)
        state.setText(String(repeating: "x", count: 2 * 1024 + 1))
        assertStatus(state, .ready, long, .save)
        state.setText(String(repeating: "x", count: 2 * 1024))
        XCTAssertNotEqual(state.status.sentence, long)
    }

    func testTheSameTriggerInTheOtherScopeStillSaves() throws {
        let global = "bd also exists for SASE recipes, which keep their own"
        // The warm catalogs cannot tell which scope holds this one, so it starts as taken.
        assertStatus(
            try card("bd", "bead"), .attention,
            "bd already expands to \"the #{project} bead\"", .blocked)
        assertStatus(try checked("bd", "bead", "check-other-scope"), .ready, global, .save)

        let sase = "cout also exists in Global. SASE recipes will use this one"
        assertStatus(try card("cout", "text", isInRecipe: true), .ready, sase, .save)
        assertStatus(
            try checked("cout", "text", "check-other-scope-sase", isInRecipe: true),
            .ready, sase, .save)
    }

    func testNotesAboutSnippetsThatSave() throws {
        assertStatus(
            try checked("miss", "then #[nope]", "check-missing-target"),
            .attention,
            "There is no snippet called nope. Obsidian stops updating until there is", .save)
        assertStatus(
            try checked("miss", "then #[nope]", "check-missing-target", isInRecipe: true),
            .attention,
            "There is no snippet called nope. Obsidian recipes stop updating until there is",
            .save)
        assertStatus(
            try checked("z", "text", "check-one-letter"),
            .ready, "Saves, but Tab skips one-letter triggers here", .save)
        let multiline = "Saves, but Tab works only in recipes and Obsidian"
        assertStatus(try card("two", "one\ntwo"), .ready, multiline, .save)
        assertStatus(
            try checked("two", "one\ntwo", "check-multiline"), .ready, multiline, .save)
        assertStatus(
            try card("two", "one\ntwo", isInRecipe: true), .ready, "two ⇥ one⏎two", .save)
    }

    func testReadyPreviewsWhatSnipstopWillInsert() throws {
        let state = try checked("cpan", "the capture panel", "check-ready")
        assertStatus(state, .ready, "cpan ⇥ the capture panel", .save)
        XCTAssertEqual(footer(state), "↩ save · ⌃S scope · esc cancel")
        XCTAssertEqual(state.capitalForm, "Cpan")
        XCTAssertNil(try card("Cpan", "text").capitalForm)

        assertStatus(
            try checked("price", "pay \\$10", "check-escaped"), .ready, "price ⇥ pay $10", .save)
        XCTAssertEqual(
            try checked("ctx", "see $1 for ${2:context}", "check-fields").status.segments,
            [
                .text("ctx ⇥ "), .text("see "), .field(index: 1, placeholder: ""),
                .text(" for "), .field(index: 2, placeholder: "context"), .text(" · 2 fields"),
            ])
    }

    func testLongTextIsCutToOneLine() throws {
        let state = try card("cpan", String(repeating: "word ", count: 200))
        XCTAssertLessThan(state.status.sentence.count, 180)
        XCTAssertTrue(state.status.sentence.hasSuffix("…"))
    }

    // MARK: - Opening

    func testASelectionIsTakenLiterally() throws {
        var state = try card(selection: "pay $10\n\n")
        XCTAssertEqual(state.conversionRequest, "pay $10")
        XCTAssertEqual(state.text, "pay $10")
        state.setTrigger("price")
        XCTAssertNil(state.checkRequest, "The text is not a template yet")
        assertStatus(state, .ready, "price ⇥ pay $10", .save)
        XCTAssertEqual(state.finishConversion(.success(.template("pay \\$10"))), .none)
        XCTAssertEqual(state.text, "pay \\$10")
        XCTAssertNil(state.conversionRequest)
        try check(&state, "check-escaped")
        assertStatus(state, .ready, "price ⇥ pay $10", .save)

        XCTAssertNil(try card(selection: "the capture panel").conversionRequest)
        XCTAssertEqual(try card(selection: " \n").text, "")
    }

    func testReturnWaitsForTheConversion() throws {
        var state = try card("price", selection: "pay $10")
        XCTAssertEqual(state.pressReturn(), .none)
        assertStatus(state, .working, "Saving…", .consumed)
        XCTAssertEqual(
            state.finishConversion(.success(.template("pay \\$10"))),
            .save(
                SnipstopSaveRequest(
                    verb: .add, trigger: "price", scope: .global, text: "pay \\$10")))

        var refused = try card("call", selection: "then #[fu] now")
        _ = refused.pressReturn()
        XCTAssertEqual(
            refused.finishConversion(
                .success(try Fixtures.decode("escape-call", as: SnipstopEscapeReply.self))), .none)
        XCTAssertFalse(refused.isLocked)
        assertStatus(
            refused, .attention,
            "#[fu] would insert another snippet. Edit the text to continue.", .blocked)
        refused.setText("then #[fu]")
        XCTAssertEqual(refused.status.returnKey, .save)
    }

    func testOtherSelectionsThatCannotBeLiteral() throws {
        var variable = try card("plan", selection: "the #{project} plan")
        XCTAssertEqual(variable.scope, .sase)
        _ = variable.finishConversion(
            .success(try Fixtures.decode("escape-variable", as: SnipstopEscapeReply.self)))
        assertStatus(
            variable, .attention, "#{project} would be filled in. Edit the text to continue.",
            .blocked)

        var unanswered = try card("price", selection: "pay $10")
        _ = unanswered.finishConversion(.failure(NoAnswer()))
        assertStatus(
            unanswered, .attention, "Could not check the selection. Edit the text to continue.",
            .blocked)
    }

    /// Typing first makes the plain `$10` a template, so Return waits until that shows.
    func testALateConversionNeverReplacesEditedText() throws {
        var state = try card("price", selection: "pay $10")
        state.setText("pay $10 now")
        assertStatus(state, .working, "Checking the text…", .blocked)
        XCTAssertEqual(state.finishConversion(.success(.template("pay \\$10"))), .none)
        XCTAssertEqual(state.text, "pay $10 now")
        XCTAssertEqual(state.pressReturn(), .none)

        let request = try XCTUnwrap(state.checkRequest)
        XCTAssertEqual(state.finishCheck(request, .failure(NoAnswer())), .none)
        assertStatus(
            state, .attention, "Could not check the text. Edit it to try again", .blocked)
        XCTAssertNil(state.checkRequest)

        state.setText("pay $10")
        try check(&state, "check-unreadable")
        XCTAssertEqual(state.status.returnKey, .blocked)
        state.setText("pay \\$10")
        try check(&state, "check-escaped")
        assertStatus(state, .ready, "price ⇥ pay $10", .save)
    }

    func testTheStartingScope() throws {
        for text in ["#{project} x", "{{ x }}", "{% if x %}"] {
            XCTAssertEqual(try card(selection: text).scope, .sase, text)
        }
        for text in ["", "see #research and %m", "one\ntwo", "#[fu]", "#{not a name}", "${1:x}"] {
            XCTAssertEqual(try card(selection: text).scope, .global, text)
        }
        XCTAssertEqual(try card(isInRecipe: true).scope, .sase)

        // Later text never moves it, and neither does anything after a flip.
        var state = try card("plan", "the #{project} plan")
        XCTAssertEqual(state.scope, .global)
        XCTAssertEqual(state.scopeLabel, "Global")
        state.flipScope()
        XCTAssertEqual(state.scopeLabel, "SASE")
        state.setText("plain")
        state.updateCatalog(try Fixtures.catalog(afterAdd: true))
        XCTAssertEqual(state.scope, .sase)
    }

    func testOpeningFromThePickerStartsInText() throws {
        let selection = NSRange(location: 3, length: 0)
        let state = State(
            origin: .picker(selection: selection, query: "cpan", row: 0), trigger: "cpan",
            catalog: try Fixtures.catalog())
        XCTAssertEqual(state.focus, .text)
        XCTAssertEqual(state.trigger, "cpan")
        XCTAssertEqual(state.origin.selection, selection)
        XCTAssertEqual(try card().focus, .trigger)
    }

    // MARK: - Checks and saves

    func testLateAndRepeatedChecks() throws {
        var state = try card("cout", "text")
        let late = try XCTUnwrap(state.checkRequest)
        state.setTrigger("cpan")
        XCTAssertEqual(state.finishCheck(late, .success(try Fixtures.reply("check-taken"))), .none)
        assertStatus(state, .ready, "cpan ⇥ text", .save)

        // A stopped check is asked again. One that failed is not, and does not block Return.
        let request = try XCTUnwrap(state.checkRequest)
        _ = state.finishCheck(request, .failure(CancellationError()))
        XCTAssertEqual(state.checkRequest, request)
        _ = state.finishCheck(request, .failure(NoAnswer()))
        XCTAssertNil(state.checkRequest)
        XCTAssertEqual(state.status.returnKey, .save)

        // A changed catalog makes every answer old.
        state.updateCatalog(try Fixtures.catalog())
        XCTAssertNil(state.checkRequest)
        state.updateCatalog(try Fixtures.catalog(afterAdd: true))
        XCTAssertEqual(state.checkRequest, request)
        XCTAssertEqual(state.collision?.canonical, "cpan")
    }

    func testAFinishedSaveSaysWhatProvesItIsLive() throws {
        var state = try saving("cpan", "the capture panel")
        let reply = try Fixtures.reply("save-add")
        XCTAssertEqual(
            state.finishSave(.success(reply)),
            .saved(
                SnipstopLiveExpectation(
                    trigger: "cpan", revision: try XCTUnwrap(reply.savedRevision),
                    isInCaptureCatalog: true)))
        XCTAssertTrue(state.isLocked, "The card stays locked until its owner closes it")

        var recipe = try card("plan", "the #{project} plan", isInRecipe: true)
        _ = recipe.pressReturn()
        guard case .saved(let live) = recipe.finishSave(.success(try Fixtures.reply("save-sase")))
        else { return XCTFail("The save finished") }
        XCTAssertFalse(live.isInCaptureCatalog)
    }

    /// The trigger was free when the card last looked. snipstop's answer wins.
    func testATriggerTakenMeanwhileKeepsTheCardOpen() throws {
        var state = try card("cout", "text", catalog: emptyCatalog())
        XCTAssertEqual(state.status.returnKey, .save)
        _ = state.pressReturn()
        XCTAssertEqual(state.finishSave(.success(try Fixtures.reply("save-raced"))), .none)
        assertStatus(
            state, .attention, "cout already expands to \"the command output below\"", .blocked)
        XCTAssertEqual(state.text, "text")
        XCTAssertEqual(state.pressEdit(), .focus(.text))
    }

    private func emptyCatalog() -> CaptureSnippetCardCatalog {
        CaptureSnippetCardCatalog(
            capture: SnipstopCatalogSnapshot(
                entries: [], tabMode: .all, revision: "sha256:0", source: .snipstop,
                authoring: 1),
            sase: SnipstopCatalogSnapshot(
                entries: [], tabMode: .all, revision: "sha256:0", source: .snipstop,
                authoring: 1))
    }

    // MARK: - Keys

    func testTabMovesBetweenTheFieldsAndEscapeCloses() throws {
        var state = try card("cpan", "text")
        XCTAssertEqual(state.pressTab(), .focus(.text))
        XCTAssertEqual(state.pressTab(), .focus(.trigger))
        XCTAssertEqual(state.pressEdit(), .none)
        XCTAssertEqual(state.pressEscape(), .close)
        XCTAssertEqual(state.origin, .editor(selection: NSRange(location: 3, length: 5)))

        var waiting = try card("price", selection: "pay $10")
        _ = waiting.pressReturn()
        XCTAssertEqual(waiting.pressEscape(), .none)
        XCTAssertFalse(waiting.isLocked, "Esc takes back a Return that is still waiting")
    }

    func testEditingAnAliasLoadsTheStoredTemplateAndComesBack() throws {
        var state = try card("Fu", "my text")
        try check(&state, "check-alias")
        XCTAssertEqual(state.pressEdit(), .focus(.text))
        XCTAssertEqual(state.title, "Edit snippet")
        XCTAssertEqual(state.trigger, "fu")
        XCTAssertEqual(state.text, "follow up")
        XCTAssertTrue(state.isTriggerLocked)
        state.setTrigger("other")
        state.setFocus(.trigger)
        state.flipScope()
        XCTAssertEqual(state.pressTab(), .none)
        XCTAssertEqual(state.trigger, "fu")
        XCTAssertEqual(state.focus, .text)
        XCTAssertEqual(state.scope, .global)
        assertStatus(state, .ready, "fu ⇥ follow up", .save)
        XCTAssertEqual(footer(state), "↩ save · esc back")

        XCTAssertEqual(state.pressEscape(), .focus(.trigger))
        XCTAssertEqual(state.title, "New snippet")
        XCTAssertEqual(state.trigger, "Fu")
        XCTAssertEqual(state.text, "my text")
        XCTAssertEqual(state.collision?.canonical, "fu")
        XCTAssertEqual(state.pressEscape(), .close)
    }

    func testEditBeforeTheCheckTakesEffectWhenItArrives() throws {
        var state = try card("cout", "text")
        XCTAssertEqual(state.pressEdit(), .none)
        XCTAssertFalse(state.isEditingStored)
        XCTAssertEqual(try check(&state, "check-taken"), .focus(.text))
        XCTAssertTrue(state.isEditingStored)

        // Typing something else instead drops the wish.
        var changed = try card("cout", "text")
        _ = changed.pressEdit()
        changed.setTrigger("cpan")
        XCTAssertEqual(try check(&changed, "check-ready"), .none)

        var unanswered = try card("cout", "text")
        _ = unanswered.pressEdit()
        let request = try XCTUnwrap(unanswered.checkRequest)
        _ = unanswered.finishCheck(request, .failure(NoAnswer()))
        assertStatus(
            unanswered, .attention, "snipstop did not give a usable answer", .blocked)
        XCTAssertEqual(unanswered.pressEdit(), .none)
        XCTAssertEqual(unanswered.checkRequest, request, "⌘E asks again")
    }

    func testAnEditSavesOverTheCatalogItWasLoadedFrom() throws {
        var state = try editingQuote()
        let loaded = try XCTUnwrap(try Fixtures.reply("check-taken-quote").facts?.beforeDigest)
        state.setText("%quote")
        XCTAssertEqual(state.checkRequest?.verb, .edit)
        XCTAssertNil(state.checkRequest?.expectedDigest)
        guard case .save(let request) = state.pressReturn() else {
            return XCTFail("An edit can be saved before its check")
        }
        XCTAssertEqual(
            request,
            SnipstopSaveRequest(
                verb: .edit, trigger: "q", scope: .global, text: "%quote",
                expectedDigest: loaded))
        guard case .saved(let live) = state.finishSave(.success(try Fixtures.reply("save-edit")))
        else { return XCTFail("The edit finished") }
        XCTAssertEqual(live.trigger, "q")
    }

    /// `q` with its stored text, loaded through a collision.
    private func editingQuote() throws -> State {
        var state = try checked("q", "text", "check-taken-quote")
        XCTAssertEqual(state.pressEdit(), .focus(.text))
        XCTAssertEqual(state.text, "%q:")
        return state
    }

    func testAnEditThatLostARaceRetriesOnlyOverTheTextItLoaded() throws {
        // By now `q` itself holds "%quote", which this card never showed.
        var state = try editingQuote()
        state.setText("%other")
        _ = state.pressReturn()
        _ = state.finishSave(.success(try Fixtures.reply("save-edit-conflict")))
        assertStatus(
            state, .attention,
            "q was changed outside this card. Go back to load it again", .blocked)
        XCTAssertEqual(state.text, "%other")

        // When only another entry changed, the reply's digest is safe to save over.
        let raw = String(decoding: try Fixtures.data("save-edit-conflict"), as: UTF8.self)
            .replacingOccurrences(of: "\"body\": \"%quote\"", with: "\"body\": \"%q:\"")
        let elsewhere = try JSONDecoder().decode(SnipstopSaveReply.self, from: Data(raw.utf8))
        state = try editingQuote()
        state.setText("%other")
        _ = state.pressReturn()
        _ = state.finishSave(.success(elsewhere))
        assertStatus(
            state, .attention, "snippets.yml changed just now. Nothing was saved.", .retry)
        guard case .save(let retry) = state.pressReturn() else {
            return XCTFail("Return should try again")
        }
        XCTAssertEqual(retry.expectedDigest, elsewhere.facts?.beforeDigest)
    }

    func testAnEditOfASnippetThatIsGone() throws {
        var state = try editingQuote()
        state.setText("text")
        try check(&state, "check-edit-not-found")
        assertStatus(state, .attention, "q is no longer stored", .blocked)
    }

    /// The conversion belongs to the new snippet, whatever the card shows when it arrives.
    func testAConversionThatArrivesDuringAnEdit() throws {
        var state = try card("cout", selection: "pay $10", catalog: emptyCatalog())
        _ = state.pressReturn()
        _ = state.pressEscape()
        XCTAssertEqual(state.conversionRequest, "pay $10")
        state.updateCatalog(try Fixtures.catalog())
        XCTAssertNotNil(state.collision)
        // No check runs until the text is a template, so ⌘E waits for both.
        XCTAssertEqual(state.pressEdit(), .none)
        XCTAssertNil(state.checkRequest)
        _ = state.finishConversion(.success(.template("pay \\$10")))
        XCTAssertEqual(try check(&state, "check-taken"), .focus(.text))
        XCTAssertEqual(state.text, "the command output below")
        XCTAssertEqual(state.pressEscape(), .focus(.trigger))
        XCTAssertEqual(state.text, "pay \\$10")
    }
}
