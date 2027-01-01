import Foundation
import XCTest

@testable import CaptureCore

/// Bob's `auto` after `%sase:`, and the keys that follow it. The replies are
/// recorded from a real Bob by `Scripts/generate-sase-auto-fixtures.sh`.
final class SaseAutoFillTests: XCTestCase {
    // MARK: - Bob's fill

    func testTheTagsLeadCarriesItsFill() throws {
        for (name, head, needsProof) in [
            ("tag-a", "Fix it", false), ("plain-tag-a", "@work+plain", true),
        ] {
            let response = try completion(name)
            let plan = try XCTUnwrap(
                CaptureTypeExpansionPlan.make(draft: "\(head) %o:a", response: response), name)
            let lead = try XCTUnwrap(plan.expansionLead, name)
            XCTAssertEqual(lead.requiresAbsentRecipe, needsProof, name)
            let fill = try XCTUnwrap(lead.fill, name)
            XCTAssertEqual(fill.baseDraft, lead.draft, name)
            XCTAssertEqual(fill.baseCaretUTF8, lead.caretUTF8, name)
            XCTAssertEqual(fill.draft, "\(head) %o:agent\n  %sase:auto ", name)
            XCTAssertEqual(fill.caretUTF8, fill.draft.utf8.count, name)
        }
    }

    func testTheShortcutsFillLeavesOneSpaceAndRemovesExactly() throws {
        for (name, caret, after, text, needsProof) in [
            ("new-sa", 10, "Fix it \n  %sase:auto |", "auto ", false),
            ("note-sa", 10, "Fix it \n  %sase:auto |\n- detail", "auto ", false),
            ("space-sa", 10, "Fix it \n  %sase:auto |\n- detail", "auto", false),
            ("bullet-sa", 12, "Fix it\n  %sase:auto |", "auto ", false),
            ("crlf-sa", 10, "Fix it \r\n  %sase:auto |\r\n- detail", "auto ", false),
            ("plain-sa", 15, "@work+plain \n  %sase:auto |", "auto ", true),
            ("routed-sa", 16, "@work+routed \n  %sase:auto |", "auto ", true),
        ] {
            let (fill, _) = try shortcut(name, caret: caret)
            XCTAssertEqual(shown(fill.draft, fill.caretUTF8), after, name)
            XCTAssertEqual(fill.text, text, name)
            XCTAssertEqual(fill.requiresAbsentRecipe, needsProof, name)
            XCTAssertTrue(fill.isUntouched, name)
            XCTAssertEqual(
                apply(fill.inserted, "", to: fill.draft), fill.baseDraft,
                "taking it back: \(name)")
        }
    }

    func testAMalformedFillIsNoFill() throws {
        let draft = "Fix it\n  %sase:"
        let caret = draft.utf8.count
        func fill(
            _ text: String = "auto ", at insertAt: Int? = nil, caret cursorAfter: Int? = nil,
            requires: CaptureExpansionLead.Requirement? = nil, in draft: String = draft
        ) -> SaseAutoFill? {
            SaseAutoFill(
                fill: CaptureSaseFill(
                    insertAt: insertAt ?? caret, text: text,
                    cursorAfter: cursorAfter ?? caret + text.utf8.count, requires: requires),
                draft: draft, caretUTF8: caret)
        }
        XCTAssertNotNil(fill())
        XCTAssertNotNil(fill(requires: .init(existingSaseBlock: "absent")))
        XCTAssertNotNil(fill("auto", caret: caret + 5, in: draft + " \n- note"))

        XCTAssertNil(fill("auto"), "no Space follows")
        XCTAssertNil(fill("auto", in: draft + " "), "the caret stops short of the Space")
        XCTAssertNil(fill(in: draft + " "), "two Spaces")
        XCTAssertNil(fill("auto  "))
        XCTAssertNil(fill(" "))
        XCTAssertNil(fill(""))
        XCTAssertNil(fill("a b "))
        XCTAssertNil(fill("auto\n"))
        for offset in [-1, 0, caret - 1, caret + 1, .max, .min] {
            XCTAssertNil(fill(at: offset), "\(offset)")
            XCTAssertNil(fill(caret: offset), "\(offset)")
        }
        XCTAssertNil(fill(requires: .init(existingSaseBlock: "present")))
        XCTAssertNil(fill(requires: .init()), "a requirement this build cannot read")
        XCTAssertNil(fill(in: String(repeating: "x", count: caret)), "not a machine slot")
    }

    func testABrokenFillNeverCostsTheEditBeforeIt() throws {
        let broken: [Any] = [
            "auto", ["insert_at": "x"], ["insert_at": 24, "text": "auto "], [String: Any](),
            ["insert_at": 23, "text": "auto ", "cursor_after": 28],
        ]
        for fill in broken {
            let lead = try completion("tag-a") { reply in
                var auto = try XCTUnwrap(reply["auto_apply"] as? [String: Any])
                var lead = try XCTUnwrap(auto["lead"] as? [String: Any])
                lead["fill"] = fill
                auto["lead"] = lead
                reply["auto_apply"] = auto
            }
            let plan = CaptureTypeExpansionPlan.make(draft: "Fix it %o:a", response: lead)
            XCTAssertEqual(
                plan?.expansionLead?.draft, "Fix it %o:agent\n  %sase:", "\(fill)")
            XCTAssertNil(plan?.expansionLead?.fill, "\(fill)")

            let reply = try rewrite("new-sa") { $0["fill"] = fill }
            XCTAssertNotNil(
                SaseDirectiveExpansion(response: reply, draft: "Fix it %sa", caretUTF8: 10),
                "\(fill)")
        }
        // A fill that asks for more than its lead promises is not trusted.
        let stricter = try completion("tag-a") { reply in
            var auto = try XCTUnwrap(reply["auto_apply"] as? [String: Any])
            var lead = try XCTUnwrap(auto["lead"] as? [String: Any])
            var fill = try XCTUnwrap(lead["fill"] as? [String: Any])
            fill["requires"] = ["existing_sase_block": "absent"]
            lead["fill"] = fill
            auto["lead"] = lead
            reply["auto_apply"] = auto
        }
        let plan = CaptureTypeExpansionPlan.make(draft: "Fix it %o:a", response: stricter)
        XCTAssertNotNil(plan?.expansionLead)
        XCTAssertNil(plan?.expansionLead?.fill)
    }

    func testFillsSurviveEncoding() throws {
        let lead = try XCTUnwrap(completion("plain-tag-a").autoApply?.lead)
        XCTAssertEqual(
            try JSONDecoder().decode(
                CaptureExpansionLead.self, from: JSONEncoder().encode(lead)), lead)
        let reply = try rewrite("plain-sa")
        XCTAssertNotNil(reply.fill?.requires)
        XCTAssertEqual(
            try JSONDecoder().decode(
                CaptureRewriteResponse.self, from: JSONEncoder().encode(reply)), reply)
    }

    // MARK: - Keys after `%o:a`

    func testTheRestOfTheTagGoesOnlyWhenItIsComplete() throws {
        XCTAssertEqual(try type("gent", after: .tag(rest: "gent")), "%sase:auto |")
        XCTAssertEqual(try type("gent ", after: .tag(rest: "gent")), "%sase:auto |")
        XCTAssertEqual(try type("gent #plan", after: .tag(rest: "gent")), "%sase:auto #plan|")
        XCTAssertEqual(try type("gent#plan", after: .tag(rest: "gent")), "%sase:auto #plan|")
        for typed in [
            "get the logs", "g", "gen", "gen t", "Gent", "general", "#plan", "x gent",
        ] {
            XCTAssertEqual(
                try type(typed, after: .tag(rest: "gent")), "%sase:auto \(typed)|", typed)
        }
        // The tag took `gen` before an existing task's preview let the fill land.
        XCTAssertEqual(try type("t", after: .tag(rest: "t")), "%sase:auto |")
        XCTAssertEqual(try type("t t", after: .tag(rest: "t")), "%sase:auto t|")
        XCTAssertEqual(try type("gent", after: .tag(rest: "")), "%sase:auto gent|")
    }

    func testOneSpaceIsAlreadyThere() throws {
        XCTAssertEqual(try type(" ", after: .tag(rest: "gent")), "%sase:auto |")
        XCTAssertEqual(try type(" #plan", after: .tag(rest: "gent")), "%sase:auto #plan|")
        XCTAssertEqual(try type("  ", after: .tag(rest: "gent")), "%sase:auto  |")
        // The Space ended the word, so `gent` is recipe text now.
        XCTAssertEqual(try type(" gent", after: .tag(rest: "gent")), "%sase:auto gent|")
    }

    func testControlKeysAreNeverText() throws {
        let (fill, expansion) = try shortcut("new-sa", caret: 10)
        for key in ["\r", "\t", "\u{1b}", "\u{7f}", "\u{F700}", "", "ab"] {
            XCTAssertEqual(
                fill.action(typed: key, trigger: .shortcut(expansion)), .passThrough,
                key.debugDescription)
        }
    }

    // MARK: - Keys after `%sa`

    func testFinishingTheShortcutByHand() throws {
        for (name, caret, slot, tail) in [
            ("new-sa", 10, "Fix it \n  ", ""), ("note-sa", 10, "Fix it \n  ", "\n- detail"),
            ("space-sa", 10, "Fix it \n  ", " \n- detail"), ("bullet-sa", 12, "Fix it\n  ", ""),
            ("crlf-sa", 10, "Fix it \r\n  ", "\r\n- detail"),
        ] {
            let (fill, expansion) = try shortcut(name, caret: caret)
            let typed = try run("se", fill, .shortcut(expansion))
            guard
                case .chooseMachine(let edit, let next) = typed.action(
                    typed: ":", trigger: .shortcut(expansion))
            else { return XCTFail(name) }
            XCTAssertEqual(shown(edit.draft, edit.caretUTF8), slot + "%sase:|" + tail, name)
            XCTAssertEqual(apply(edit.range, edit.replacement, to: typed.draft), edit.draft, name)
            XCTAssertTrue(next.matches(draft: edit.draft, caretUTF8: edit.caretUTF8), name)
            XCTAssertTrue(next.opensMachineMenu, name)
            XCTAssertNil(next.backspaceEdit, "the word is finished: \(name)")

            guard
                case .clearRecipe(let clear) = typed.action(
                    typed: "!", trigger: .shortcut(expansion))
            else { return XCTFail(name) }
            XCTAssertEqual(shown(clear.draft, clear.caretUTF8), slot + "%sase!|" + tail, name)
            XCTAssertEqual(
                apply(clear.range, clear.replacement, to: typed.draft), clear.draft, name)
        }
        for typed in ["search", "s", "see", "#plan", "!", ":"] {
            let (fill, expansion) = try shortcut("new-sa", caret: 10)
            XCTAssertEqual(
                try type(typed, fill, .shortcut(expansion)), "Fix it \n  %sase:auto \(typed)|")
        }
    }

    // MARK: - The task's stored recipe

    func testTheShortcutReadsTheRecipeFromAParseAFewKeysOld() throws {
        for (task, state) in [("plain", SaseStoredRecipe.absent), ("routed", .present)] {
            let draft = "@work+\(task) %sa"
            let caret = draft.utf8.count
            let report = try preview("\(task)-space")
            for name in ["\(task)", "\(task)-space", "\(task)-percent", "\(task)-s", "\(task)-sa"] {
                let parse = try parse(name)
                XCTAssertEqual(
                    SaseStoredRecipe.atShortcut(
                        endingAt: caret, in: draft, parse: parse, preview: report),
                    state, name)
                XCTAssertEqual(
                    SaseStoredRecipe.atShortcut(
                        endingAt: caret, in: draft, parse: parse, preview: nil),
                    .unknown, name)
            }
            // Another task, a newer draft, or a longer gap proves nothing.
            let other = try parse(task == "plain" ? "routed-sa" : "plain-sa")
            XCTAssertEqual(
                SaseStoredRecipe.atShortcut(
                    endingAt: caret, in: draft, parse: other, preview: report), .unknown)
            XCTAssertEqual(
                SaseStoredRecipe.atShortcut(
                    endingAt: caret, in: draft + "x", parse: try parse("\(task)-sa"),
                    preview: report), .unknown)
            XCTAssertEqual(
                SaseStoredRecipe.atShortcut(
                    endingAt: caret + 2, in: "@work+\(task)  x%sa", parse: try parse(task),
                    preview: report), .unknown)
        }
    }

    // MARK: - Preview line and menu

    func testThePreviewLineEndsWithBobsWords() throws {
        func line(_ name: String) throws -> SaseMachinePreviewLine? {
            SaseMachinePreviewLine(
                capture: try preview(name), ordinal: 1, parse: try parse(name), hues: [:])
        }
        let picked = try XCTUnwrap(line("tag-auto"))
        XCTAssertEqual(picked.machine, "apollo")
        XCTAssertEqual(picked.hue, .orange, "from the pick, since `auto` has no hue")
        XCTAssertEqual(picked.pickSummary, "auto · 40% free")
        XCTAssertEqual(picked.accessibilityLabel, "runs on apollo, auto · 40% free")

        let named = try XCTUnwrap(line("tag-apollo"))
        XCTAssertNil(named.pickSummary)
        XCTAssertEqual(named.accessibilityLabel, "runs on apollo")
    }

    func testABrokenPickStillNamesTheMachine() throws {
        for pick in ["x", 3, [String: Any](), ["source": "auto"]] as [Any] {
            let data = try altered("preview-tag-auto") { $0["machine_pick"] = pick }
            let capture = try JSONDecoder().decode(CaptureCommandSuccess.self, from: data)
            XCTAssertEqual(capture.machine, "apollo", "\(pick)")
            XCTAssertNil(capture.machinePick, "\(pick)")
        }
    }

    // MARK: - What a finished capture says

    func testOnePickLeadsTheTitleAndGivesItsReason() throws {
        let saved = try preview("tag-auto")
        let notice = try XCTUnwrap(CaptureMachinePickNotice(captures: [saved]))
        XCTAssertEqual(notice.title("Task captured"), "🟠 apollo · Task captured")
        XCTAssertEqual(notice.reasonLines, ["auto · 40% free"])
        XCTAssertEqual(notice.body("Fix it"), "auto · 40% free\nFix it")
        XCTAssertEqual(notice.body(""), "auto · 40% free")
        XCTAssertEqual(notice.statusText, "runs on apollo · auto · 40% free")
        XCTAssertEqual(
            CaptureMachinePickNotice.batchLine("Task -> dev.md: Fix it", for: saved),
            "🟠 apollo · Task -> dev.md: Fix it (auto · 40% free)")
    }

    func testSeveralPicksKeepTheirOrderAndAreNamedOnce() throws {
        let apollo = try picked("apollo", "orange", "auto · 40% free")
        let athena = try picked("athena", "blue", "auto · 20% free")
        let notice = try XCTUnwrap(
            CaptureMachinePickNotice(captures: [
                try preview("tag-apollo"), apollo, athena, apollo,
            ]))
        XCTAssertEqual(
            notice.title("4 items captured"), "🟠 apollo 🔵 athena · 4 items captured")
        XCTAssertEqual(
            notice.reasonLines, ["🟠 apollo · auto · 40% free", "🔵 athena · auto · 20% free"])
        XCTAssertEqual(notice.statusText, "runs on apollo, athena · auto")
    }

    func testOneMachineWithSeveralReasonsLabelsEach() throws {
        let first = try picked("apollo", "orange", "auto · 40% free")
        let second = try picked("apollo", "orange", "auto · 15% free")
        let same = try XCTUnwrap(CaptureMachinePickNotice(captures: [first, first]))
        XCTAssertEqual(same.reasonLines, ["auto · 40% free"])
        XCTAssertEqual(same.statusText, "runs on apollo · auto · 40% free")

        let notice = try XCTUnwrap(CaptureMachinePickNotice(captures: [first, second, first]))
        XCTAssertEqual(notice.label, "🟠 apollo")
        XCTAssertEqual(
            notice.reasonLines, ["🟠 apollo · auto · 40% free", "🟠 apollo · auto · 15% free"])
        XCTAssertEqual(notice.statusText, "runs on apollo · auto")
    }

    func testABlankReasonLeavesNoSeparatorBehind() throws {
        for summary in ["", "  "] {
            let saved = try picked("apollo", "orange", summary)
            let notice = try XCTUnwrap(CaptureMachinePickNotice(captures: [saved]))
            XCTAssertEqual(notice.title("Task captured"), "🟠 apollo · Task captured")
            XCTAssertEqual(notice.reasonLines, [])
            XCTAssertEqual(notice.body("Fix it"), "Fix it")
            XCTAssertEqual(notice.statusText, "runs on apollo")
            XCTAssertEqual(
                CaptureMachinePickNotice.batchLine("Fix it", for: saved), "🟠 apollo · Fix it")
        }
    }

    func testEveryHueHasACircle() throws {
        for (hue, circle) in [
            ("blue", "🔵"), ("aqua", "🔵"), ("orange", "🟠"), ("yellow", "🟡"), ("green", "🟢"),
            ("violet", "🟣"), ("magenta", "🟣"), ("red", "🔴"), ("plaid", "⚪️"), (nil, "⚪️"),
        ] as [(String?, String)] {
            let notice = CaptureMachinePickNotice(captures: [try picked("apollo", hue, "auto")])
            XCTAssertEqual(notice?.label, "\(circle) apollo", hue ?? "no hue")
        }
    }

    func testOnlyBobsOwnPickIsANotice() throws {
        XCTAssertNil(CaptureMachinePickNotice(captures: []))
        let manual = try preview("tag-apollo")
        XCTAssertEqual(manual.machine, "apollo")
        XCTAssertNil(CaptureMachinePickNotice(captures: [manual]))
        XCTAssertEqual(CaptureMachinePickNotice.batchLine("Fix it", for: manual), "Fix it")

        let pick: [String: Any] = ["source": "auto", "hue": "orange", "summary": "auto"]
        var other = pick
        other["source"] = "default"
        for (machine, pick) in [
            ("apollo", "x"), ("apollo", ["source": "auto"]), ("apollo", other),
            ("", pick), (" ", pick), (nil, pick),
        ] as [(String?, Any)] {
            let data = try altered("preview-tag-auto") {
                $0["machine"] = machine
                $0["machine_pick"] = pick
            }
            let saved = try JSONDecoder().decode(CaptureCommandSuccess.self, from: data)
            XCTAssertNil(
                CaptureMachinePickNotice(captures: [saved]), "\(machine ?? "nil") \(pick)")
        }
    }

    func testTheAutoRowIsLastAndNeutral() throws {
        let menu = CapturePlaceMenuPresentation(
            response: try completion("tag-menu"), selectedIndex: 0)
        XCTAssertEqual(menu.rows.map(\.label), ["athena", "apollo", "hypnos", "auto"])
        let auto = try XCTUnwrap(menu.rows.last)
        XCTAssertNil(auto.hue)
        XCTAssertNil(auto.acceleratorRange)
        XCTAssertEqual(auto.detail, "picks apollo · 40% free")
        XCTAssertEqual(menu.rows[2].detail, "laptop · 4 free · not automatic")
    }

    func testShiftReturnKeepsTheWordForBob() throws {
        let parse = try parse("tag-plan")
        let edit = try XCTUnwrap(
            SasePreload.promotionEdit(
                draft: parse.input, caretUTF16: parse.input.utf16.count, parse: parse))
        XCTAssertEqual(
            (parse.input as NSString).replacingCharacters(
                in: edit.replacementRange, with: edit.replacementText),
            "Fix it %o:agent\n```sase @auto\n#plan\n```")
    }

    // MARK: - Helpers

    /// Types into the editor the way the app does, and shows the last line.
    private func type(_ keys: String, after trigger: SaseAutoFill.Trigger) throws -> String {
        let plan = try XCTUnwrap(
            CaptureTypeExpansionPlan.make(draft: "Fix it %o:a", response: completion("tag-a")))
        let fill = try XCTUnwrap(plan.expansionLead?.fill)
        let result = try type(keys, fill, trigger)
        return String(result.dropFirst("Fix it %o:agent\n  ".count))
    }

    private func type(
        _ keys: String, _ fill: SaseAutoFill, _ trigger: SaseAutoFill.Trigger
    ) throws -> String {
        var fill: SaseAutoFill? = fill.following(trigger)
        var draft = try XCTUnwrap(fill).draft
        var caret = try XCTUnwrap(fill).caretUTF8
        for key in keys.map(String.init) {
            let action = fill?.action(typed: key, trigger: trigger) ?? .passThrough
            switch action {
            case .consume(let next):
                fill = next
                continue
            case .finishTag(let edit, let next):
                XCTAssertEqual(apply(edit.range, edit.replacement, to: draft), edit.draft)
                (draft, caret, fill) = (edit.draft, edit.caretUTF8, next)
                continue
            case .chooseMachine(let edit, _), .clearRecipe(let edit):
                (draft, caret, fill) = (edit.draft, edit.caretUTF8, nil)
                continue
            case .extendSpelling(let next):
                fill = next
            case .insertPayload(let scope):
                XCTAssertTrue(scope.contains(caretUTF8: caret, in: draft), key)
                fill = nil
            case .passThrough:
                fill = nil
            }
            draft = apply(CaptureRange(start: caret, end: caret), key, to: draft)
            caret += key.utf8.count
            if let fill { XCTAssertTrue(fill.matches(draft: draft, caretUTF8: caret), key) }
        }
        return shown(draft, caret)
    }

    private func run(
        _ keys: String, _ fill: SaseAutoFill, _ trigger: SaseAutoFill.Trigger
    ) throws -> SaseAutoFill {
        var fill = fill.following(trigger)
        for key in keys.map(String.init) {
            guard case .extendSpelling(let next) = fill.action(typed: key, trigger: trigger)
            else {
                XCTFail("\(key) is not part of the word")
                return fill
            }
            XCTAssertFalse(next.isUntouched)
            fill = next
        }
        return fill
    }

    private func shortcut(
        _ name: String, caret: Int
    ) throws -> (SaseAutoFill, SaseDirectiveExpansion) {
        let reply = try rewrite(name)
        let expansion = try XCTUnwrap(
            SaseDirectiveExpansion(response: reply, draft: reply.input, caretUTF8: caret), name)
        XCTAssertTrue(expansion.opensMachineMenu, name)
        let fill = try XCTUnwrap(
            SaseAutoFill(
                fill: XCTUnwrap(reply.fill, name), draft: expansion.draft,
                caretUTF8: expansion.caretUTF8), name)
        return (fill, expansion)
    }

    private func shown(_ draft: String, _ caretUTF8: Int) -> String {
        apply(CaptureRange(start: caretUTF8, end: caretUTF8), "|", to: draft)
    }

    /// Edits bytes, because Swift reads `\r\n` as one character.
    private func apply(_ range: CaptureRange, _ text: String, to draft: String) -> String {
        var bytes = Array(draft.utf8)
        bytes.replaceSubrange(range.start..<range.end, with: Array(text.utf8))
        return String(decoding: bytes, as: UTF8.self)
    }

    private func picked(
        _ machine: String, _ hue: String?, _ summary: String
    ) throws -> CaptureCommandSuccess {
        let data = try altered("preview-tag-auto") {
            var pick = ["source": "auto", "summary": summary]
            pick["hue"] = hue
            $0["machine"] = machine
            $0["machine_pick"] = pick
        }
        return try JSONDecoder().decode(CaptureCommandSuccess.self, from: data)
    }

    private func altered(
        _ name: String, _ change: (inout [String: Any]) throws -> Void
    ) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sase-auto/\(name).json")
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        try change(&object)
        return try JSONSerialization.data(withJSONObject: object)
    }

    private func completion(
        _ name: String, _ change: (inout [String: Any]) throws -> Void = { _ in }
    ) throws -> CaptureCompletionResponse {
        try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: altered("complete-\(name)", change))
    }

    private func rewrite(
        _ name: String, _ change: (inout [String: Any]) throws -> Void = { _ in }
    ) throws -> CaptureRewriteResponse {
        try JSONDecoder().decode(
            CaptureRewriteResponse.self, from: altered("rewrite-\(name)", change))
    }

    private func parse(_ name: String) throws -> CaptureParseResponse {
        try JSONDecoder().decode(
            CaptureParseResponse.self, from: altered("parse-\(name)") { _ in })
    }

    private func preview(_ name: String) throws -> CaptureCommandSuccess {
        try JSONDecoder().decode(
            CaptureCommandSuccess.self, from: altered("preview-\(name)") { _ in })
    }
}
