import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureEditorHighlightTests: XCTestCase {
    func testSaseMarkerAndRecipeKeepTheirOwnInkInLightAndDarkAppearances() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sase-block/parse-agent.json")
        let parse = try JSONDecoder().decode(
            CaptureParseResponse.self, from: Data(contentsOf: url))
        let ranges = try XCTUnwrap(validatedSpanRanges(in: parse.input, spans: parse.spans))

        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            try XCTUnwrap(NSAppearance(named: appearance)).performAsCurrentDrawingAppearance {
                var text = AttributedString(parse.input)
                XCTAssertFalse(
                    CapturePanelModel.paintHighlighting(
                        &text, parse: parse, draft: parse.input, ranges: ranges
                    ))
                let directive = NSColor(CaptureEditorPalette.color(for: .directive))
                let payload = NSColor(CaptureEditorPalette.color(for: .saseBlockPayload))
                XCTAssertEqual(
                    Self.strings(in: text, where: {
                        guard let color = $0.foregroundColor else { return false }
                        return NSColor(color) == directive
                    }),
                    ["%sase:"]
                )
                XCTAssertEqual(
                    Self.strings(in: text, where: {
                        guard let color = $0.foregroundColor else { return false }
                        return NSColor(color) == payload
                    }),
                    ["#plan"]
                )
                XCTAssertEqual(String(text.characters), parse.input)
            }
        }
    }

    func testClearAndUnfinishedSaseMarkersUseDirectiveSpans() throws {
        for name in ["clear", "unfinished", "screenshot-empty"] {
            let url = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/sase-block/parse-\(name).json")
            let parse = try JSONDecoder().decode(
                CaptureParseResponse.self, from: Data(contentsOf: url))
            let markerSpans = parse.spans.filter { $0.kind == "directive" }
            XCTAssertFalse(markerSpans.isEmpty, "\(name) has no Bob directive span")
            let ranges = try XCTUnwrap(validatedSpanRanges(in: parse.input, spans: markerSpans))
            var text = AttributedString(parse.input)
            XCTAssertFalse(
                CapturePanelModel.paintHighlighting(
                    &text, parse: parse, draft: parse.input, ranges: ranges
                ))
            let teal = NSColor(CaptureEditorPalette.color(for: .directive))
            XCTAssertEqual(
                Self.strings(in: text, where: {
                    guard let color = $0.foregroundColor else { return false }
                    return NSColor(color) == teal
                }),
                markerSpans.compactMap { span in
                    stringRange(in: parse.input, start: span.start, end: span.end)
                        .map { String(parse.input[$0]) }
                }
            )
        }
    }

    func testRecipeTintAndIncompleteHintsRequireGrammar52() throws {
        for (name, hint) in [
            ("tail", nil as String?),
            ("empty", "Add a recipe after %sase:"),
            ("unclosed", "Close the ```sase fence"),
        ] {
            let url = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/sase-block/parse-\(name).json")
            let parse = try JSONDecoder().decode(
                CaptureParseResponse.self, from: Data(contentsOf: url))
            let supported = CaptureParseResponse(
                ok: true, schemaVersion: 1, grammar: 52, input: parse.input, body: parse.body,
                mode: parse.mode, needs: parse.needs, spans: parse.spans
            )
            let old = CaptureParseResponse(
                ok: true, schemaVersion: 1, grammar: 51, input: parse.input, body: parse.body,
                mode: parse.mode, needs: parse.needs, spans: parse.spans
            )
            XCTAssertEqual(CapturePanelModel.pickerNeed(in: parse)?.statusText, hint)
            XCTAssertNil(CapturePanelModel.pickerNeed(in: old))

            let ranges = try XCTUnwrap(validatedSpanRanges(in: parse.input, spans: parse.spans))
            for response in [supported, old] {
                var text = AttributedString(parse.input)
                XCTAssertFalse(
                    CapturePanelModel.paintHighlighting(
                        &text, parse: response, draft: parse.input, ranges: ranges)
                )
                let tint = NSColor(CaptureEditorPalette.color(for: .saseBlockPayload))
                let painted = Self.strings(in: text) { run in
                    guard let color = run.foregroundColor else { return false }
                    return NSColor(color) == tint
                }
                let expected = ranges.compactMap { item -> String? in
                    guard CaptureGrammarGate.supportsSaseBlocks(response.grammar),
                        item.span.kind == "sase_block_payload",
                        !item.range.isEmpty
                    else { return nil }
                    return String(parse.input[item.range])
                }
                XCTAssertEqual(painted, expected)
            }
        }
    }

    func testDrawerBulletSpanUsesDrawerPalette() throws {
        let draft = "- REQUIREMENTS"
        let span = CaptureSpan(start: 2, end: 14, kind: "drawer_bullet")
        let parse = Self.parse(draft: draft, spans: [span])
        var text = AttributedString(draft)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: [span]))

        XCTAssertEqual(captureSemanticCategory(forSpan: span), .section)
        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )
        let drawerColor = NSColor(CaptureEditorPalette.color(for: .section))
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                guard let color = run.foregroundColor else {
                    return false
                }
                return NSColor(color) == drawerColor
            }),
            ["REQUIREMENTS"]
        )
    }

    func testDrawerTitlesAreSemiboldAndDelimitersDimAwayFromCaret() throws {
        let draft = "- **API Design**"
        let spans = [
            CaptureSpan(start: 2, end: 4, kind: "drawer_marker"),
            CaptureSpan(start: 4, end: 14, kind: "drawer_bullet"),
            CaptureSpan(start: 14, end: 16, kind: "drawer_marker"),
        ]
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))
        var text = AttributedString(draft)

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &text, parse: parse, draft: draft, ranges: ranges, cursorUTF8: 0
            ))

        let titleRange = try XCTUnwrap(stringRange(in: draft, start: 4, end: 14))
        let titleLower = try XCTUnwrap(AttributedString.Index(titleRange.lowerBound, within: text))
        let expectedFont = Font.system(.body, design: .monospaced).weight(.semibold)
        let titleRun = try XCTUnwrap(text.runs.first(where: { $0.range.contains(titleLower) }))
        XCTAssertEqual(titleRun.font, expectedFont)
        XCTAssertEqual(
            try Self.foregroundColor(in: text, start: 4, end: 14),
            NSColor(CaptureEditorPalette.color(for: .section))
        )
        XCTAssertEqual(
            try Self.foregroundColor(in: text, start: 2, end: 4),
            NSColor.tertiaryLabelColor
        )
        XCTAssertEqual(
            try Self.foregroundColor(in: text, start: 14, end: 16),
            NSColor.tertiaryLabelColor
        )

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &text, parse: parse, draft: draft, ranges: ranges, cursorUTF8: 3
            ))
        XCTAssertEqual(try Self.foregroundColor(in: text, start: 2, end: 4), .labelColor)
        XCTAssertEqual(
            try Self.foregroundColor(in: text, start: 14, end: 16),
            NSColor.tertiaryLabelColor
        )

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &text, parse: parse, draft: draft, ranges: ranges, cursorUTF8: 14
            ))
        XCTAssertEqual(
            try Self.foregroundColor(in: text, start: 2, end: 4),
            NSColor.tertiaryLabelColor
        )
        XCTAssertEqual(try Self.foregroundColor(in: text, start: 14, end: 16), .labelColor)
    }

    func testThemeTintDoesNotLeakPastNameDuringRepaint() throws {
        let draft = "Add bar @bob:theme-day-strip-bar#vibe=\n\nFix theme highlighting! @bob"
        let theme = CapturePomodoroThemeRef(
            key: "vibe",
            name: "vibe",
            hue: .orange,
            hueSource: "hash",
            start: 33,
            end: 37
        )
        let spans = Self.screenshotSpans(theme: theme)
        var text = AttributedString(draft)
        try Self.setAttributes(on: &text, start: 33, end: 37) {
            $0.backgroundColor = .orange
            $0.inlinePresentationIntent = .emphasized
        }
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )
        XCTAssertEqual(Self.strings(in: text, where: { $0.backgroundColor != nil }), ["vibe"])
        XCTAssertTrue(Self.strings(in: text, where: { $0.inlinePresentationIntent != nil }).isEmpty)
    }

    func testUnknownThemeHasNoTint() throws {
        let draft = "Add bar @bob:theme-day-strip-bar#vibe=\n\nFix theme highlighting! @bob"
        let theme = CapturePomodoroThemeRef(
            key: "vibe",
            name: "vibe",
            hue: .orange,
            hueSource: "hash",
            known: false,
            start: 33,
            end: 37
        )
        let spans = Self.screenshotSpans(theme: theme)
        var text = AttributedString(draft)
        try Self.setAttributes(on: &text, start: 33, end: 37) {
            $0.backgroundColor = .orange
        }
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )
        XCTAssertTrue(Self.strings(in: text, where: { $0.backgroundColor != nil }).isEmpty)
    }

    func testRelationLabelItalicDoesNotLeakIntoFollowingText() throws {
        let draft = "Use this @mac_inbox+owner ~tasks:target|follow next"
        let spans = [
            CaptureSpan(start: 9, end: 19, kind: "sub_bullet_route"),
            CaptureSpan(start: 20, end: 25, kind: "sub_bullet_block_id"),
            CaptureSpan(start: 26, end: 27, kind: "relation_sigil"),
            CaptureSpan(start: 27, end: 32, kind: "relation_note"),
            CaptureSpan(start: 33, end: 39, kind: "relation_block_id"),
            CaptureSpan(start: 39, end: 40, kind: "relation_label_separator"),
            CaptureSpan(start: 40, end: 46, kind: "relation_label"),
        ]
        var text = AttributedString(draft)
        try Self.setAttributes(on: &text, start: 46, end: draft.utf8.count) {
            $0.inlinePresentationIntent = .emphasized
        }
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )
        XCTAssertEqual(Self.strings(in: text, where: { $0.inlinePresentationIntent != nil }), ["follow"])
    }

    func testCancelLabelSpanUsesCancelledTintAndItalic() throws {
        let draft = "Use this @cash+sell ~invest:now|\"duplicate of\" next"
        let spans = [
            CaptureSpan(start: 9, end: 14, kind: "sub_bullet_route"),
            CaptureSpan(start: 15, end: 19, kind: "sub_bullet_block_id"),
            CaptureSpan(start: 20, end: 21, kind: "relation_sigil"),
            CaptureSpan(start: 21, end: 27, kind: "relation_note"),
            CaptureSpan(start: 28, end: 31, kind: "relation_block_id"),
            CaptureSpan(start: 31, end: 32, kind: "relation_label_separator"),
            CaptureSpan(
                start: 33,
                end: 45,
                kind: "relation_label",
                cancelsSource: true
            ),
        ]
        var text = AttributedString(draft)
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertEqual(
            captureSemanticCategory(forSpan: spans[6]),
            .relationCancelLabel
        )
        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { $0.inlinePresentationIntent != nil }),
            ["duplicate of"]
        )
        let cancelColor = NSColor(CaptureEditorPalette.color(for: .relationCancelLabel))
        let labelColor = NSColor(CaptureEditorPalette.color(for: .relationLabel))
        XCTAssertNotEqual(cancelColor, labelColor)
        let painted = Self.strings(in: text, where: { run in
            guard let color = run.foregroundColor else {
                return false
            }
            return NSColor(color) == cancelColor
        })
        XCTAssertEqual(painted, ["duplicate of"])
    }

    func testCreateFormProjectNoteMarkerWearsOneManilaChip() throws {
        let draft = "Finish it @cash^goog-exit@#admin"
        let spans = [
            CaptureSpan(start: 10, end: 15, kind: "task_block_id_route", projectNote: "create"),
            CaptureSpan(start: 15, end: 16, kind: "project_note_separator", projectNote: "create"),
            CaptureSpan(start: 16, end: 25, kind: "task_block_id", projectNote: "create"),
            CaptureSpan(start: 25, end: 26, kind: "project_note_marker", projectNote: "create"),
            CaptureSpan(start: 27, end: 32, kind: "pomodoro_name"),
        ]
        var text = AttributedString(draft)
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )

        // One contiguous chip over the whole marker; the `#` and the Pomodoro
        // name after it stay unwashed so `#admin` reads as a separate object.
        XCTAssertEqual(
            Self.strings(in: text, where: { $0.backgroundColor != nil }).joined(),
            "@cash^goog-exit@"
        )
        let wash = CaptureEditorPalette.projectNoteWash(increaseContrast: false)
        XCTAssertEqual(
            Self.strings(in: text, where: { $0.backgroundColor == wash }).joined(),
            "@cash^goog-exit@"
        )
        let route = NSColor(CaptureEditorPalette.color(for: .route))
        let brown = NSColor(CaptureEditorPalette.color(for: .projectNoteName))
        XCTAssertNotEqual(route, brown)
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == route } ?? false
            }),
            ["@cash"]
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == brown } ?? false
            }).joined(),
            "^goog-exit@"
        )
        XCTAssertEqual(
            NSColor(CaptureEditorPalette.color(for: .projectNoteSeal)),
            brown
        )
    }

    func testOfferFormProjectNoteMarkerKeepsBrownNameAndGreenSeals() throws {
        let draft = "Finish it @cash:goog-exit@#admin"
        let spans = [
            CaptureSpan(start: 10, end: 15, kind: "pomodoro_route", projectNote: "offer"),
            CaptureSpan(start: 15, end: 16, kind: "project_note_separator", projectNote: "offer"),
            CaptureSpan(start: 16, end: 25, kind: "pomodoro_block_id", projectNote: "offer"),
            CaptureSpan(
                start: 25,
                end: 26,
                kind: "project_note_offer_marker",
                projectNote: "offer"
            ),
            CaptureSpan(start: 27, end: 32, kind: "pomodoro_name"),
        ]
        var text = AttributedString(draft)
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )

        XCTAssertEqual(
            Self.strings(in: text, where: { $0.backgroundColor != nil }).joined(),
            "@cash:goog-exit@"
        )
        let green = NSColor(CaptureEditorPalette.color(for: .projectNoteOfferSeal))
        let brown = NSColor(CaptureEditorPalette.color(for: .projectNoteName))
        XCTAssertNotEqual(green, brown)
        // The `:` and `@` go green ("will be linked"); the name stays brown.
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == green } ?? false
            }),
            [":", "@"]
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == brown } ?? false
            }),
            ["goog-exit"]
        )
    }

    func testGeneratedOfferParseWashesOnlyTheMarkerAndLeavesTheNamePlain() throws {
        // Real bob output (Scripts/generate-project-note-offer-fixtures.sh): the
        // named offer parse carries `pomodoro_name.themes`. Bob reports `admin` as
        // an unknown hash-hued theme, so the name wears neither the manila wash
        // nor a theme tint; the `:` and `@` keep the offer seal color.
        let parse = try Self.fixtureParse("capture-parse-project-note-offer.json")
        let draft = parse.input
        XCTAssertEqual(draft, "Finish it @cash:goog-exit@#admin")
        let nameSpan = try XCTUnwrap(parse.spans.first { $0.kind == "pomodoro_name" })
        XCTAssertNil(nameSpan.projectNote)
        let theme = try XCTUnwrap(nameSpan.themes.first)
        XCTAssertEqual(theme.key, "admin")
        XCTAssertFalse(theme.known)
        XCTAssertEqual(theme.hueSource, "hash")
        XCTAssertEqual(theme.start, nameSpan.start)
        XCTAssertEqual(theme.end, nameSpan.end)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: parse.spans))
        var text = AttributedString(draft)

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )

        let wash = CaptureEditorPalette.projectNoteWash(increaseContrast: false)
        XCTAssertEqual(
            Self.strings(in: text, where: { $0.backgroundColor != nil }).joined(),
            "@cash:goog-exit@"
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { $0.backgroundColor == wash }).joined(),
            "@cash:goog-exit@"
        )
        let green = NSColor(CaptureEditorPalette.color(for: .projectNoteOfferSeal))
        let greenRuns = Self.strings(in: text) { run in
            run.foregroundColor.map { NSColor($0) == green } ?? false
        }
        XCTAssertEqual(greenRuns, [":", "@"])
    }

    func testProjectNoteChipDoesNotWashThemeNameAndKeepsItsTint() throws {
        let draft = "Finish it @cash^goog-exit@#admin"
        let theme = CapturePomodoroThemeRef(
            key: "admin",
            name: "admin",
            hue: .orange,
            hueSource: "hash",
            start: 27,
            end: 32
        )
        let spans = [
            CaptureSpan(start: 10, end: 15, kind: "task_block_id_route", projectNote: "create"),
            CaptureSpan(start: 15, end: 16, kind: "project_note_separator", projectNote: "create"),
            CaptureSpan(start: 16, end: 25, kind: "task_block_id", projectNote: "create"),
            CaptureSpan(start: 25, end: 26, kind: "project_note_marker", projectNote: "create"),
            CaptureSpan(start: 27, end: 32, kind: "pomodoro_name", themes: [theme]),
        ]
        var text = AttributedString(draft)
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )

        // The theme pill is its own tint, not the manila wash.
        let wash = CaptureEditorPalette.projectNoteWash(increaseContrast: false)
        XCTAssertEqual(
            Self.strings(in: text, where: { $0.backgroundColor == wash }).joined(),
            "@cash^goog-exit@"
        )
        XCTAssertEqual(
            Self.strings(in: text, where: {
                $0.backgroundColor != nil && $0.backgroundColor != wash
            }),
            ["admin"]
        )
    }

    func testSpansWithoutProjectNoteModifierGetNoWash() throws {
        // An older bob sends the seal span with no modifier: no chip. The
        // kind-only seal color still applies; the ID stays an ordinary ID.
        let draft = "Finish it @cash^goog-exit@"
        let spans = [
            CaptureSpan(start: 10, end: 15, kind: "task_block_id_route"),
            CaptureSpan(start: 16, end: 25, kind: "task_block_id"),
            CaptureSpan(start: 25, end: 26, kind: "project_note_marker"),
        ]
        var text = AttributedString(draft)
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )

        XCTAssertTrue(Self.strings(in: text, where: { $0.backgroundColor != nil }).isEmpty)
        let seal = NSColor(CaptureEditorPalette.color(for: .projectNoteSeal))
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == seal } ?? false
            }),
            ["@"]
        )
    }

    func testUnknownProjectNoteModifierWashesWithoutRecoloring() throws {
        let draft = "Finish it @cash^goog-exit@"
        let spans = [
            CaptureSpan(start: 10, end: 15, kind: "task_block_id_route", projectNote: "future"),
            CaptureSpan(start: 15, end: 16, kind: "project_note_separator", projectNote: "future"),
            CaptureSpan(start: 16, end: 25, kind: "task_block_id", projectNote: "future"),
            CaptureSpan(start: 25, end: 26, kind: "project_note_marker", projectNote: "future"),
        ]
        var text = AttributedString(draft)
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )

        XCTAssertEqual(
            Self.strings(in: text, where: { $0.backgroundColor != nil }).joined(),
            "@cash^goog-exit@"
        )
        let indigo = NSColor(CaptureEditorPalette.color(for: .blockID))
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == indigo } ?? false
            }),
            ["goog-exit"]
        )
    }

    func testIncreaseContrastRaisesTheManilaWash() {
        XCTAssertNotEqual(
            CaptureEditorPalette.projectNoteWash(increaseContrast: false),
            CaptureEditorPalette.projectNoteWash(increaseContrast: true)
        )
    }

    func testRepaintClearsTheChipWhenTheSealIsDeleted() throws {
        // Typed text inherits attributes, so a repaint for a draft whose marker
        // lost its seal must drop every background the chip left behind.
        let sealed = "Finish it @cash^goog-exit@"
        let sealedSpans = [
            CaptureSpan(start: 10, end: 15, kind: "task_block_id_route", projectNote: "create"),
            CaptureSpan(start: 15, end: 16, kind: "project_note_separator", projectNote: "create"),
            CaptureSpan(start: 16, end: 25, kind: "task_block_id", projectNote: "create"),
            CaptureSpan(start: 25, end: 26, kind: "project_note_marker", projectNote: "create"),
        ]
        var text = AttributedString(sealed)
        let sealedRanges = try XCTUnwrap(validatedSpanRanges(in: sealed, spans: sealedSpans))
        CapturePanelModel.paintHighlighting(
            &text,
            parse: Self.parse(draft: sealed, spans: sealedSpans),
            draft: sealed,
            ranges: sealedRanges
        )
        XCTAssertFalse(Self.strings(in: text, where: { $0.backgroundColor != nil }).isEmpty)

        let bare = "Finish it @cash^goog-exit"
        text = AttributedString(bare)
        // Simulate the inherited wash on the new draft before the repaint.
        try Self.setAttributes(on: &text, start: 10, end: 25) {
            $0.backgroundColor = CaptureEditorPalette.projectNoteWash(increaseContrast: false)
        }
        let bareSpans = [
            CaptureSpan(start: 10, end: 15, kind: "task_block_id_route"),
            CaptureSpan(start: 16, end: 25, kind: "task_block_id"),
        ]
        let bareRanges = try XCTUnwrap(validatedSpanRanges(in: bare, spans: bareSpans))
        CapturePanelModel.paintHighlighting(
            &text,
            parse: Self.parse(draft: bare, spans: bareSpans),
            draft: bare,
            ranges: bareRanges
        )
        XCTAssertTrue(Self.strings(in: text, where: { $0.backgroundColor != nil }).isEmpty)
    }

    func testWhitespaceOnlyDraftClearsInheritedTint() throws {
        let model = CapturePanelModel()
        var text = AttributedString("  ")
        try Self.setAttributes(on: &text, start: 0, end: 2) {
            $0.backgroundColor = .orange
        }
        model.attributedDraft = text

        model.editorTextDidChange(cursorUTF8Offset: 2)

        XCTAssertTrue(Self.strings(in: model.attributedDraft, where: { $0.backgroundColor != nil }).isEmpty)
    }

    func testUnconfiguredThemeGetsDashedUnderlineOnceCaretLeavesTheName() throws {
        let draft = "Add bar @bob:theme-day-strip-bar#vibe=\n\nFix theme highlighting! @bob"
        let theme = CapturePomodoroThemeRef(
            key: "vibe",
            name: "vibe",
            hueSource: "unconfigured",
            configured: false,
            start: 33,
            end: 37
        )
        let spans = Self.screenshotSpans(theme: theme)
        var text = AttributedString(draft)
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))
        let dashed = NSUnderlineStyle([.single, .patternDash])

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &text,
                parse: parse,
                draft: draft,
                ranges: ranges,
                cursorUTF8: 0
            )
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { $0.underlineStyle == dashed }),
            ["vibe"]
        )
        XCTAssertTrue(Self.strings(in: text, where: { $0.backgroundColor != nil }).isEmpty)
    }

    func testTaskTypeNameTintLeavesSigilTertiary() throws {
        let draft = "Fix it #fix"
        let theme = CapturePomodoroThemeRef(
            key: "fix",
            name: "FIX",
            hue: .blue,
            hueSource: "config",
            configured: true,
            start: 8,
            end: 11
        )
        let spans = [
            CaptureSpan(start: 7, end: 11, kind: "task_type", themes: [theme])
        ]
        var text = AttributedString(draft)
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )
        XCTAssertEqual(Self.strings(in: text, where: { $0.backgroundColor != nil }), ["fix"])
        let tertiary = NSColor(CaptureEditorPalette.color(for: .taskType))
        let sigil = Self.strings(in: text, where: { run in
            guard let color = run.foregroundColor else {
                return false
            }
            return NSColor(color) == tertiary
        })
        XCTAssertTrue(sigil.contains("#"))
        XCTAssertFalse(sigil.contains("fix"))
    }

    func testTaskTypeUnicodeOffsetsPaintNameOnly() throws {
        let draft = "Fix 🧰 it #fix"
        let theme = CapturePomodoroThemeRef(
            key: "fix",
            name: "FIX",
            hue: .blue,
            hueSource: "config",
            configured: true,
            start: 13,
            end: 16
        )
        let spans = [
            CaptureSpan(start: 12, end: 16, kind: "task_type", themes: [theme])
        ]
        var text = AttributedString(draft)
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )
        XCTAssertEqual(Self.strings(in: text, where: { $0.backgroundColor != nil }), ["fix"])
    }

    func testUnknownTaskTypeDashedWhenCaretLeavesName() throws {
        let draft = "Fix it #nope"
        let theme = CapturePomodoroThemeRef(
            key: "nope",
            name: "NOPE",
            hueSource: "unconfigured",
            known: false,
            configured: false,
            start: 8,
            end: 12
        )
        let spans = [
            CaptureSpan(start: 7, end: 12, kind: "task_type", themes: [theme])
        ]
        var text = AttributedString(draft)
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))
        let dashed = NSUnderlineStyle([.single, .patternDash])

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &text, parse: parse, draft: draft, ranges: ranges, cursorUTF8: 0)
        )
        XCTAssertEqual(Self.strings(in: text, where: { $0.underlineStyle == dashed }), ["nope"])
        XCTAssertTrue(Self.strings(in: text, where: { $0.backgroundColor != nil }).isEmpty)
    }

    func testUnknownTaskTypeHasNoMarkWhileCaretIsInTheName() throws {
        let draft = "Fix it #nope"
        let theme = CapturePomodoroThemeRef(
            key: "nope",
            name: "NOPE",
            hueSource: "unconfigured",
            known: false,
            configured: false,
            start: 8,
            end: 12
        )
        let spans = [
            CaptureSpan(start: 7, end: 12, kind: "task_type", themes: [theme])
        ]
        var text = AttributedString(draft)
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &text, parse: parse, draft: draft, ranges: ranges, cursorUTF8: 11)
        )
        XCTAssertTrue(Self.strings(in: text, where: { $0.underlineStyle != nil }).isEmpty)
        XCTAssertTrue(Self.strings(in: text, where: { $0.backgroundColor != nil }).isEmpty)
    }

    func testMalformedTaskTypeThemeRangeIsSkipped() throws {
        let draft = "#fix"
        let theme = CapturePomodoroThemeRef(
            key: "fix",
            name: "FIX",
            hue: .blue,
            hueSource: "config",
            configured: true,
            start: 9,
            end: 2
        )
        let spans = [
            CaptureSpan(start: 0, end: 4, kind: "task_type", themes: [theme])
        ]
        var text = AttributedString(draft)
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )
        XCTAssertTrue(Self.strings(in: text, where: { $0.backgroundColor != nil }).isEmpty)
    }

    func testUnconfiguredThemeHasNoMarkWhileCaretIsInTheName() throws {
        let draft = "Add bar @bob:theme-day-strip-bar#vibe=\n\nFix theme highlighting! @bob"
        let theme = CapturePomodoroThemeRef(
            key: "vibe",
            name: "vibe",
            hueSource: "unconfigured",
            configured: false,
            start: 33,
            end: 37
        )
        let spans = Self.screenshotSpans(theme: theme)
        var text = AttributedString(draft)
        try Self.setAttributes(on: &text, start: 33, end: 37) {
            $0.underlineStyle = NSUnderlineStyle([.single, .patternDash])
            $0.underlineColor = NSColor.systemOrange.withAlphaComponent(0.7)
        }
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &text,
                parse: parse,
                draft: draft,
                ranges: ranges,
                cursorUTF8: 35
            )
        )
        XCTAssertTrue(Self.strings(in: text, where: { $0.underlineStyle != nil }).isEmpty)
        XCTAssertTrue(Self.strings(in: text, where: { $0.underlineColor != nil }).isEmpty)
    }

    private static func screenshotSpans(theme: CapturePomodoroThemeRef) -> [CaptureSpan] {
        [
            CaptureSpan(start: 8, end: 12, kind: "pomodoro_route"),
            CaptureSpan(start: 13, end: 32, kind: "pomodoro_block_id"),
            CaptureSpan(start: 33, end: 37, kind: "pomodoro_name", themes: [theme]),
            CaptureSpan(start: 37, end: 38, kind: "pomodoro_start"),
            CaptureSpan(start: 64, end: 68, kind: "route"),
        ]
    }

    private static func fixtureParse(_ name: String) throws -> CaptureParseResponse {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
            .appendingPathComponent(name)
        return try JSONDecoder().decode(CaptureParseResponse.self, from: Data(contentsOf: url))
    }

    func testGmailUrlSpanPaintsLikeRefUrl() throws {
        let draft =
            "Follow up https://mail.google.com/mail/u/0/#inbox/FMfcgzQhWTsNRgxMhQNwhZDfgqwXpPsx"
        let url = String(draft.dropFirst("Follow up ".count))
        let span = CaptureSpan(
            start: 10,
            end: 82,
            kind: "gmail_url",
            key: "1a0b9eb2cc26ab96",
            gmail: CaptureGmailSpanMetadata(
                verdict: "decoded", dateHint: "2026-09-19T13:46:32.514+00:00")
        )
        var text = AttributedString(draft)
        let parse = Self.parse(draft: draft, spans: [span])
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: [span]))

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )

        let link = NSColor(CaptureEditorPalette.color(for: .link))
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == link } ?? false
            }),
            [url]
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { $0.underlineStyle == .single }),
            [url]
        )
    }

    func testRecordSpansPaintRouteChipKeysAndValuesWithoutInsertingEmoji() throws {
        let parse = try Self.fixtureParse("record-parse-complete.json")
        let draft = parse.input
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: parse.spans))
        var text = AttributedString(draft)

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )
        XCTAssertEqual(String(text.characters), draft)

        let routeColor = NSColor(CaptureEditorPalette.color(for: .recordRoute))
        let keyColor = NSColor(CaptureEditorPalette.color(for: .recordFieldKey))
        let setColor = NSColor(
            CaptureEditorPalette.recordFieldValueColor(state: "set")
        )
        let wash = CaptureEditorPalette.recordRouteWash(increaseContrast: false)
        XCTAssertNotEqual(routeColor, setColor)

        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == routeColor } ?? false
            }),
            ["@eat/"]
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { $0.backgroundColor == wash }).joined(),
            "@eat/"
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == keyColor } ?? false
            }),
            ["status", "category", "location"]
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == setColor } ?? false
            }),
            ["liked", "Ramen", "Clark"]
        )
    }

    func testTwoRecordTypesKeepCopyOffsetsAndPaintBothRouteWashes() throws {
        let parse = try Self.fixtureParse("record-parse-two-records.json")
        let draft = parse.input
        XCTAssertEqual(draft, "Ramen Nagi @eat/\n\nTalk Python @podcasts/")
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: parse.spans))
        var text = AttributedString(draft)

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )
        XCTAssertEqual(String(text.characters), draft)
        XCTAssertEqual(
            Self.strings(in: text, where: { $0.backgroundColor != nil }),
            ["@eat/", "@podcasts/"]
        )
        let adornments = CaptureRecordRouteAdornment.all(in: parse)
        XCTAssertEqual(adornments.map(\.emoji), ["🍽️", "🎙️"])
        XCTAssertFalse(draft.contains("🍽️"))
        XCTAssertFalse(draft.contains("🎙️"))
    }

    func testRecordRouteStartGlyphIsClearWhenAdorned() throws {
        let parse = try Self.fixtureParse("record-parse-complete.json")
        let draft = parse.input
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: parse.spans))
        var text = AttributedString(draft)
        let routeColor = NSColor(CaptureEditorPalette.color(for: .recordRoute))
        let wash = CaptureEditorPalette.recordRouteWash(increaseContrast: false)

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &text,
                parse: parse,
                draft: draft,
                ranges: ranges,
                concealRouteStartGlyphs: true
            )
        )
        XCTAssertEqual(String(text.characters), draft)
        XCTAssertEqual(
            Self.strings(in: text, where: Self.isClearForeground),
            ["@"]
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == routeColor } ?? false
            }),
            ["eat/"]
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { $0.backgroundColor == wash }).joined(),
            "@eat/"
        )
    }

    func testRecordRouteStartGlyphStaysVisibleWithoutEmojiMetadata() throws {
        let parse = try Self.fixtureParse("record-parse-old-bob.json")
        let draft = parse.input
        XCTAssertEqual(draft, "Ramen Nagi @eat/")
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: parse.spans))
        var text = AttributedString(draft)

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &text,
                parse: parse,
                draft: draft,
                ranges: ranges,
                concealRouteStartGlyphs: true
            )
        )
        XCTAssertEqual(String(text.characters), draft)
        XCTAssertTrue(Self.strings(in: text, where: Self.isClearForeground).isEmpty)
        XCTAssertTrue(draft.contains("@"))
    }

    func testRecordRouteStartGlyphStaysVisibleWhileSubmittingOrLocked() throws {
        let parse = try Self.fixtureParse("record-parse-complete.json")
        let draft = parse.input
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: parse.spans))
        var text = AttributedString(draft)
        let routeColor = NSColor(CaptureEditorPalette.color(for: .recordRoute))

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &text,
                parse: parse,
                draft: draft,
                ranges: ranges,
                concealRouteStartGlyphs: false
            )
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == routeColor } ?? false
            }),
            ["@eat/"]
        )
        XCTAssertTrue(Self.strings(in: text, where: Self.isClearForeground).isEmpty)

        let model = CapturePanelModel()
        XCTAssertTrue(model.showsRecordRouteEmoji)
        model.isSubmitting = true
        XCTAssertFalse(model.showsRecordRouteEmoji)
        model.isSubmitting = false
        model.setEditorInputLockedForTests(true)
        XCTAssertFalse(model.showsRecordRouteEmoji)
    }

    func testTwoRecordTypesConcealBothRouteStartGlyphsWithoutChangingCopy() throws {
        let parse = try Self.fixtureParse("record-parse-two-records.json")
        let draft = parse.input
        XCTAssertEqual(draft, "Ramen Nagi @eat/\n\nTalk Python @podcasts/")
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: parse.spans))
        var text = AttributedString(draft)

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &text,
                parse: parse,
                draft: draft,
                ranges: ranges,
                concealRouteStartGlyphs: true
            )
        )
        XCTAssertEqual(String(text.characters), draft)
        XCTAssertEqual(
            Self.strings(in: text, where: Self.isClearForeground),
            ["@", "@"]
        )
        // Concealing the start glyph splits the wash run at `@`, matching
        // testRecordRouteStartGlyphIsClearWhenAdorned.
        XCTAssertEqual(
            Self.strings(in: text, where: { $0.backgroundColor != nil }),
            ["@", "eat/", "@", "podcasts/"]
        )
        XCTAssertFalse(draft.contains("🍽️"))
        XCTAssertFalse(draft.contains("🎙️"))
    }

    func testRecordUnicodeOffsetsPaintTheRouteNotASlicedGrapheme() throws {
        let parse = try Self.fixtureParse("record-parse-unicode.json")
        let draft = parse.input
        XCTAssertEqual(draft, "Café Møø @eat/")
        XCTAssertEqual(("Café Møø " as String).utf8.count, 12)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: parse.spans))
        var text = AttributedString(draft)

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )
        XCTAssertEqual(String(text.characters), draft)
        XCTAssertEqual(
            Self.strings(in: text, where: { $0.backgroundColor != nil }),
            ["@eat/"]
        )
    }

    func testRecordMultilineValueRangesFollowByteOffsets() throws {
        let draft = "Café Møø @eat/\n- status:: liked"
        XCTAssertEqual(("Café Møø " as String).utf8.count, 12)
        let routeStart = ("Café Møø " as String).utf8.count
        let valueStart = draft.utf8.count - "liked".utf8.count
        let spans = [
            CaptureSpan(start: routeStart, end: routeStart + 5, kind: "record_route"),
            CaptureSpan(
                start: valueStart,
                end: valueStart + 5,
                kind: "record_field_value",
                key: "status"
            ),
        ]
        let record = CaptureRecord(
            action: "create",
            label: "Restaurant",
            fields: [
                CaptureRecordField(
                    key: "status",
                    label: "Status",
                    kind: "choices",
                    required: true,
                    state: "set",
                    display: "Liked",
                    range: CaptureRange(start: valueStart, end: valueStart + 5),
                    valueRanges: [CaptureRange(start: valueStart, end: valueStart + 5)]
                )
            ]
        )
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: draft,
            body: "Café Møø",
            mode: "record_note",
            spans: spans,
            record: record
        )
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))
        var text = AttributedString(draft)

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )
        XCTAssertEqual(String(text.characters), draft)
        let setColor = NSColor(CaptureEditorPalette.recordFieldValueColor(state: "set"))
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == setColor } ?? false
            }),
            ["liked"]
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { $0.backgroundColor != nil }),
            ["@eat/"]
        )
    }

    func testRecordFieldValueUsesTheOwningItemsStateNotTheFirstRecord() throws {
        let draft = "One @eat/\n- status:: liked\n\nTwo @eat/\n- status:: nope"
        let firstValue = CaptureSpan(
            start: 21,
            end: 26,
            kind: "record_field_value",
            key: "status"
        )
        let secondValue = CaptureSpan(
            start: 49,
            end: 53,
            kind: "record_field_value",
            key: "status"
        )
        let firstRecord = CaptureRecord(
            action: "create",
            label: "Restaurant",
            missing: [],
            fields: [
                CaptureRecordField(
                    key: "status",
                    label: "Status",
                    kind: "choices",
                    required: true,
                    state: "set",
                    display: "Liked",
                    range: CaptureRange(start: 21, end: 26)
                )
            ]
        )
        let secondRecord = CaptureRecord(
            action: "create",
            label: "Restaurant",
            missing: [],
            fields: [
                CaptureRecordField(
                    key: "status",
                    label: "Status",
                    kind: "choices",
                    required: true,
                    state: "invalid",
                    range: CaptureRange(start: 49, end: 53)
                )
            ]
        )
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: draft,
            body: "One",
            mode: "record_note",
            spans: [firstValue, secondValue],
            items: [
                CaptureParseItem(
                    index: 1,
                    range: CaptureRange(start: 0, end: 26),
                    lineStart: 1,
                    lineEnd: 2,
                    body: "One",
                    mode: "record_note",
                    record: firstRecord
                ),
                CaptureParseItem(
                    index: 2,
                    range: CaptureRange(start: 28, end: 53),
                    lineStart: 4,
                    lineEnd: 5,
                    body: "Two",
                    mode: "record_note",
                    record: secondRecord
                ),
            ],
            record: firstRecord
        )
        XCTAssertEqual(
            CaptureRecordPresentation.record(matching: firstValue, in: parse)?.fields.first?.state,
            "set"
        )
        XCTAssertEqual(
            CaptureRecordPresentation.record(matching: secondValue, in: parse)?.fields.first?.state,
            "invalid"
        )

        let ranges = try XCTUnwrap(
            validatedSpanRanges(in: draft, spans: [firstValue, secondValue])
        )
        var text = AttributedString(draft)
        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )

        let setColor = NSColor(CaptureEditorPalette.recordFieldValueColor(state: "set"))
        let invalidColor = NSColor(CaptureEditorPalette.recordFieldValueColor(state: "invalid"))
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == setColor } ?? false
            }),
            ["liked"]
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == invalidColor } ?? false
            }),
            ["nope"]
        )
    }

    func testRecordRefSpanUsesResolutionStateColor() throws {
        let draft = "@eat/nagi\n- note +west_1"
        let resolved = CaptureSpan(
            start: 17,
            end: 24,
            kind: "record_ref",
            key: "west_1",
            title: "Pizza",
            state: "resolved",
            path: "eat/west_1.md"
        )
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: draft,
            body: "",
            mode: "record_note",
            spans: [resolved]
        )
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: [resolved]))
        var text = AttributedString(draft)
        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )
        let resolvedColor = NSColor(CaptureEditorPalette.recordRefColor(state: "resolved"))
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == resolvedColor } ?? false
            }),
            ["+west_1"]
        )

        let unknown = CaptureSpan(
            start: 17,
            end: 22,
            kind: "record_ref",
            key: "nope",
            state: "unknown"
        )
        let unknownDraft = "@eat/nagi\n- note +nope"
        let unknownParse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: unknownDraft,
            body: "",
            mode: "record_note",
            spans: [unknown]
        )
        let unknownRanges = try XCTUnwrap(
            validatedSpanRanges(in: unknownDraft, spans: [unknown])
        )
        var unknownText = AttributedString(unknownDraft)
        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &unknownText, parse: unknownParse, draft: unknownDraft, ranges: unknownRanges)
        )
        let unknownColor = NSColor(CaptureEditorPalette.recordRefColor(state: "unknown"))
        XCTAssertEqual(
            Self.strings(in: unknownText, where: { run in
                run.foregroundColor.map { NSColor($0) == unknownColor } ?? false
            }),
            ["+nope"]
        )

        let unclassifiedSpan = CaptureSpan(
            start: 17,
            end: 29,
            kind: "record_ref",
            key: "ninja_sushi"
        )
        let unclassifiedDraft = "@eat/nagi\n- note +ninja_sushi"
        let unclassifiedParse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: unclassifiedDraft,
            body: "",
            mode: "record_note",
            spans: [unclassifiedSpan]
        )
        let unclassifiedRanges = try XCTUnwrap(
            validatedSpanRanges(in: unclassifiedDraft, spans: [unclassifiedSpan])
        )
        var unclassifiedText = AttributedString(unclassifiedDraft)
        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &unclassifiedText,
                parse: unclassifiedParse,
                draft: unclassifiedDraft,
                ranges: unclassifiedRanges
            )
        )
        let neutralColor = NSColor(CaptureEditorPalette.recordRefColor(state: nil))
        XCTAssertEqual(
            Self.strings(in: unclassifiedText, where: { run in
                run.foregroundColor.map { NSColor($0) == neutralColor } ?? false
            }),
            ["+ninja_sushi"]
        )
    }

    func testMalformedSpansClearStaleRoutePaint() throws {
        let parse = try Self.fixtureParse("record-parse-complete.json")
        let draft = parse.input
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: parse.spans))
        var text = AttributedString(draft)

        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &text,
                parse: parse,
                draft: draft,
                ranges: ranges,
                concealRouteStartGlyphs: true
            )
        )
        XCTAssertEqual(Self.strings(in: text, where: Self.isClearForeground), ["@"])
        XCTAssertFalse(Self.strings(in: text, where: { $0.backgroundColor != nil }).isEmpty)

        let route = try XCTUnwrap(parse.spans.first { $0.kind == "record_route" })
        let overlapping = [
            route,
            CaptureSpan(start: route.start + 1, end: route.end, kind: "record_stem"),
        ]
        XCTAssertNil(validatedSpanRanges(in: draft, spans: overlapping))
        let ignored = CapturePanelModel.applyEditorHighlighting(
            &text,
            parse: Self.parse(draft: draft, spans: overlapping),
            draft: draft,
            ranges: nil,
            concealRouteStartGlyphs: true
        )
        XCTAssertTrue(ignored)
        XCTAssertTrue(Self.strings(in: text, where: Self.isClearForeground).isEmpty)
        XCTAssertTrue(Self.strings(in: text, where: { $0.backgroundColor != nil }).isEmpty)
        XCTAssertEqual(String(text.characters), draft)
    }

    func testRecordStemAndUnknownKindsStayOnTheirPalettes() throws {
        let draft = "Ramen Nagi @eat/^custom-stem extra"
        let spans = [
            CaptureSpan(start: 11, end: 16, kind: "record_route"),
            CaptureSpan(start: 16, end: 28, kind: "record_stem"),
            CaptureSpan(start: 29, end: 34, kind: "record_future_kind"),
        ]
        var text = AttributedString(draft)
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertEqual(captureSemanticCategory(forSpanKind: "record_stem"), .recordStem)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "record_future_kind"), .neutral)
        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )

        let stemColor = NSColor(CaptureEditorPalette.color(for: .recordStem))
        let neutral = NSColor(CaptureEditorPalette.color(for: .neutral))
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == stemColor } ?? false
            }),
            ["^custom-stem"]
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == neutral } ?? false
            }),
            ["extra"]
        )
        XCTAssertEqual(String(text.characters), draft)
    }

    func testFreshSpanUsesReviewedBlueDistinctFromScheduleAndDirective() throws {
        let draft = "Fix %f %s %c"
        let spans = [
            CaptureSpan(start: 4, end: 6, kind: "fresh"),
            CaptureSpan(start: 7, end: 9, kind: "schedule"),
            CaptureSpan(start: 10, end: 12, kind: "directive"),
        ]
        var text = AttributedString(draft)
        let parse = Self.parse(draft: draft, spans: spans)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))

        XCTAssertEqual(captureSemanticCategory(forSpanKind: "fresh"), .fresh)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "schedule"), .schedule)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "directive"), .directive)
        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        )

        let fresh = NSColor(CaptureEditorPalette.color(for: .fresh))
        let schedule = NSColor(CaptureEditorPalette.color(for: .schedule))
        let directive = NSColor(CaptureEditorPalette.color(for: .directive))
        XCTAssertNotEqual(fresh, schedule)
        XCTAssertNotEqual(fresh, directive)
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == fresh } ?? false
            }),
            ["%f"]
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == schedule } ?? false
            }),
            ["%s"]
        )
        XCTAssertEqual(
            Self.strings(in: text, where: { run in
                run.foregroundColor.map { NSColor($0) == directive } ?? false
            }),
            ["%c"]
        )
        XCTAssertEqual(String(text.characters), draft)
    }

    func testNotebookCreateSectionUsesDottedUnderlineAndExistingClearsIt() throws {
        let draft = "@dev_nvim#Wireguard"
        let start = "@dev_nvim#".utf8.count
        let create = CaptureSpan(
            start: start,
            end: draft.utf8.count,
            kind: "section",
            notebook: true,
            sectionAction: "create",
            title: "Wireguard"
        )
        var text = AttributedString(draft)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: [create]))
        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &text,
                parse: Self.parse(draft: draft, spans: [create]),
                draft: draft,
                ranges: ranges
            )
        )
        let dotted = NSUnderlineStyle([.single, .patternDot])
        XCTAssertEqual(
            Self.strings(in: text, where: { $0.underlineStyle == dotted }),
            ["Wireguard"]
        )

        let existing = CaptureSpan(
            start: start,
            end: draft.utf8.count,
            kind: "section",
            notebook: true,
            sectionAction: "existing",
            title: "Wireguard"
        )
        let existingRanges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: [existing]))
        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &text,
                parse: Self.parse(draft: draft, spans: [existing]),
                draft: draft,
                ranges: existingRanges
            )
        )
        XCTAssertTrue(Self.strings(in: text, where: { $0.underlineStyle == dotted }).isEmpty)
        XCTAssertEqual(String(text.characters), draft)
    }

    func testIncreaseContrastRaisesTheRecordRouteWash() {
        XCTAssertNotEqual(
            CaptureEditorPalette.recordRouteWash(increaseContrast: false),
            CaptureEditorPalette.recordRouteWash(increaseContrast: true)
        )
    }

    func testRequirementChipPaintsOnlyThreeBytesAtEveryDepth() throws {
        let draft = "Ship 🧭\n- [ ] hand req"
        let start = "Ship 🧭\n- ".utf8.count
        for depth in [1, 2, 3, 16] {
            let span = CaptureSpan(start: start, end: start + 4, kind: "req_marker", depth: depth)
            let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: [span]))
            var text = AttributedString(draft)
            // Simulate attributes inherited from the old concealed marker.
            text.foregroundColor = .clear
            text.backgroundColor = .orange
            XCTAssertFalse(
                CapturePanelModel.paintHighlighting(
                    &text, parse: Self.parse(draft: draft, spans: [span]),
                    draft: draft, ranges: ranges, concealRouteStartGlyphs: true
                )
            )
            XCTAssertEqual(String(text.characters), draft)
            XCTAssertEqual(Self.strings(in: text, where: { $0.backgroundColor != nil }), ["[ ]"])
            XCTAssertEqual(Self.strings(in: text, where: { $0.foregroundColor != nil }), ["[ ]"])
            XCTAssertEqual(Self.strings(in: text, where: { $0.foregroundColor == .teal }), ["[ ]"])
            XCTAssertTrue(Self.strings(in: text, where: Self.isClearForeground).isEmpty)
            let wash = CaptureEditorPalette.requirementWash(
                increaseContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            )
            XCTAssertEqual(Self.strings(in: text, where: { $0.backgroundColor == wash }), ["[ ]"])
        }
    }

    func testRequirementWashUsesRecordRouteContrastLevels() {
        XCTAssertEqual(
            CaptureEditorPalette.requirementWash(increaseContrast: false), .teal.opacity(0.16))
        XCTAssertEqual(
            CaptureEditorPalette.requirementWash(increaseContrast: true), .teal.opacity(0.28))
    }

    func testRequirementChipRequiresBobsDepthBearingSpan() throws {
        let draft = "- [ ] hand req"
        for spans in [
            [],
            [CaptureSpan(start: 2, end: 6, kind: "req_marker")],
            [CaptureSpan(start: 2, end: 6, kind: "req_marker", depth: 0)],
            [CaptureSpan(start: 2, end: 5, kind: "req_marker", depth: 1)],
        ] {
            var text = AttributedString(draft)
            let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: spans))
            CapturePanelModel.paintHighlighting(
                &text, parse: Self.parse(draft: draft, spans: spans), draft: draft, ranges: ranges
            )
            XCTAssertTrue(Self.strings(in: text, where: { $0.backgroundColor != nil }).isEmpty)
            XCTAssertTrue(Self.strings(in: text, where: Self.isClearForeground).isEmpty)
        }
    }

    func testRequirementChipPaintIsIndependentOfCaretAndOverlayGate() throws {
        let draft = "- [ ] hand req"
        let span = CaptureSpan(start: 2, end: 6, kind: "req_marker", depth: 1)
        let parse = Self.parse(draft: draft, spans: [span])
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: [span]))
        var expected = AttributedString(draft)
        CapturePanelModel.paintHighlighting(&expected, parse: parse, draft: draft, ranges: ranges)
        for cursor in [0, 2, 3, 4, 5, 6, draft.utf8.count] {
            for concealRoute in [false, true] {
                var text = AttributedString(draft)
                CapturePanelModel.paintHighlighting(
                    &text, parse: parse, draft: draft, ranges: ranges,
                    cursorUTF8: cursor, concealRouteStartGlyphs: concealRoute
                )
                XCTAssertEqual(text, expected)
            }
        }
    }

    func testRequirementSelectionCallbacksNeverWriteAttributedDraft() throws {
        let model = CapturePanelModel()
        let draft = "- [ ] hand req"
        let span = CaptureSpan(start: 2, end: 6, kind: "req_marker", depth: 1)
        let parse = Self.parse(draft: draft, spans: [span])
        model.plainDraft = draft
        model.latestParse = parse
        model.applyEditorHighlightingForTests(parse: parse, draft: draft, cursorUTF8: 0)
        let painted = model.attributedDraft
        var paints = 0
        let observer = model.editor.$attributedDraft.dropFirst().sink { _ in paints += 1 }
        defer { observer.cancel() }

        for cursor in [0, 2, 4, 6, draft.utf8.count] {
            let index = try XCTUnwrap(
                attributedStringIndex(in: model.attributedDraft, utf8Offset: cursor)
            )
            model.editorSelection = AttributedTextSelection(insertionPoint: index)
            model.editorSelectionDidChange(to: model.editorSelection)
            XCTAssertEqual(model.attributedDraft, painted)
        }
        let lower = try XCTUnwrap(attributedStringIndex(in: model.attributedDraft, utf8Offset: 3))
        let upper = try XCTUnwrap(attributedStringIndex(in: model.attributedDraft, utf8Offset: 10))
        model.editorSelection = AttributedTextSelection(range: lower..<upper)
        model.editorSelectionDidChange(to: model.editorSelection)
        XCTAssertEqual(model.attributedDraft, painted)
        XCTAssertEqual(paints, 0)
    }

    func testRangeSelectionBlocksAnalysisPaint() throws {
        let model = CapturePanelModel()
        let draft = "Buy milk @errands"
        let span = CaptureSpan(start: 9, end: 17, kind: "route")
        let parse = Self.parse(draft: draft, spans: [span])
        model.plainDraft = draft
        model.latestParse = parse
        model.applyEditorHighlightingForTests(parse: parse, draft: draft, cursorUTF8: 0)
        let painted = model.attributedDraft
        XCTAssertEqual(
            Self.strings(in: painted, where: { $0.foregroundColor != nil }).joined(),
            "@errands"
        )
        let lower = try XCTUnwrap(attributedStringIndex(in: model.attributedDraft, utf8Offset: 9))
        let upper = try XCTUnwrap(
            attributedStringIndex(in: model.attributedDraft, utf8Offset: 13)
        )
        model.editorSelection = AttributedTextSelection(range: lower..<upper)
        var draftPublishes = 0
        var selectionPublishes = 0
        let draftObserver = model.editor.$attributedDraft.dropFirst().sink { _ in
            draftPublishes += 1
        }
        let selectionObserver = model.editor.$editorSelection.dropFirst().sink { _ in
            selectionPublishes += 1
        }
        defer {
            draftObserver.cancel()
            selectionObserver.cancel()
        }

        model.applyParseForTests(parse, draft: draft)

        XCTAssertEqual(draftPublishes, 0)
        XCTAssertEqual(selectionPublishes, 0)
        XCTAssertEqual(model.attributedDraft, painted)
        XCTAssertEqual(model.utf8SelectionRange(of: model.editorSelection), 9..<13)
    }

    func testDeferredPaintResolvesOnCollapse() throws {
        let model = CapturePanelModel()
        let draft = "Buy milk @errands"
        let span = CaptureSpan(start: 9, end: 17, kind: "route")
        let parse = Self.parse(draft: draft, spans: [span])
        model.editor.replacePlainText(draft)
        let lower = try XCTUnwrap(attributedStringIndex(in: model.attributedDraft, utf8Offset: 9))
        let upper = try XCTUnwrap(
            attributedStringIndex(in: model.attributedDraft, utf8Offset: 13)
        )
        model.editorSelection = AttributedTextSelection(range: lower..<upper)

        model.applyParseForTests(parse, draft: draft)
        XCTAssertTrue(
            Self.strings(in: model.attributedDraft, where: { $0.foregroundColor != nil }).isEmpty
        )

        let caret = try XCTUnwrap(attributedStringIndex(in: model.attributedDraft, utf8Offset: 17))
        model.editorSelection = AttributedTextSelection(insertionPoint: caret)
        model.applyParseForTests(parse, draft: draft, cursorUTF8: 17)
        XCTAssertEqual(
            Self.strings(in: model.attributedDraft, where: { $0.foregroundColor != nil }).joined(),
            "@errands"
        )
    }

    func testCaretSelectionStillPaints() throws {
        let model = CapturePanelModel()
        let draft = "Buy milk @errands"
        let span = CaptureSpan(start: 9, end: 17, kind: "route")
        let parse = Self.parse(draft: draft, spans: [span])
        model.editor.replacePlainText(draft)
        let caret = try XCTUnwrap(attributedStringIndex(in: model.attributedDraft, utf8Offset: 17))
        model.editorSelection = AttributedTextSelection(insertionPoint: caret)
        var paints = 0
        let observer = model.editor.$attributedDraft.dropFirst().sink { _ in paints += 1 }
        defer { observer.cancel() }

        model.applyParseForTests(parse, draft: draft, cursorUTF8: draft.utf8.count)

        XCTAssertEqual(paints, 1)
        XCTAssertEqual(
            Self.strings(in: model.attributedDraft, where: { $0.foregroundColor != nil }).joined(),
            "@errands"
        )
    }

    func testPickerClearRestoresRequirementChip() {
        let draft = "Ship 🧭\n- [ ] hand req"
        let start = "Ship 🧭\n- ".utf8.count
        let span = CaptureSpan(start: start, end: start + 4, kind: "req_marker", depth: 1)
        let marker = CaptureRange(start: start, end: start + 4)
        let wash = CaptureEditorPalette.requirementWash(
            increaseContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        )
        for dismissPanel in [false, true] {
            let model = CapturePanelModel()
            model.installBlockIDPickerForPreviews(
                field: nil, candidates: [], context: "task_block_id",
                replacement: marker, draft: draft, restoreCursor: start + 2
            )
            // Exercise an overlapping marker range, including the unwashed space.
            model.pickerMarkerHighlight = marker
            model.applyEditorHighlightingForTests(
                parse: Self.parse(draft: draft, spans: [span]), draft: draft)
            XCTAssertEqual(
                Self.strings(in: model.attributedDraft, where: { $0.backgroundColor != nil }).joined(),
                "[ ] "
            )
            if dismissPanel {
                model.prepareForDismissal()
            } else {
                model.cancelPicker()
            }
            XCTAssertNil(model.picker)
            XCTAssertNil(model.pickerMarkerHighlight)
            XCTAssertEqual(model.collapsedSelectionUTF8Offset(), start + 2)
            XCTAssertEqual(
                Self.strings(in: model.attributedDraft, where: { $0.backgroundColor != nil }),
                ["[ ]"]
            )
            XCTAssertEqual(
                Self.strings(in: model.attributedDraft, where: { $0.backgroundColor == wash }),
                ["[ ]"]
            )
            XCTAssertEqual(
                Self.strings(in: model.attributedDraft, where: { $0.foregroundColor == .teal }),
                ["[ ]"]
            )
            XCTAssertEqual(model.plainDraft, draft)
            XCTAssertTrue(
                Self.strings(in: model.attributedDraft, where: Self.isClearForeground).isEmpty)
        }
    }

    func testRequirementSpaceExpansionAndImmediateBackspace() async throws {
        let (model, editor) = Self.requirementEditor("Ship 🧭\n- [")
        defer { model.closeRetainingDraft() }
        model.noteRequirementMarkerExpansionIntent(
            typed: " ", text: editor.string, selectedRange: editor.selectedRange(),
            hasMarkedText: false
        )
        editor.insertText(" ", replacementRange: editor.selectedRange())
        model.plainDraft = editor.string
        model.editorTextDidChange(cursorUTF8Offset: editor.string.utf8.count)
        try await Self.waitForRequirement { model.plainDraft == "Ship 🧭\n- [ ] " }
        XCTAssertEqual(editor.string, "Ship 🧭\n- [ ] ")
        XCTAssertEqual(editor.selectedRange().location, (editor.string as NSString).length)
        XCTAssertTrue(
            CapturePanelController.deleteRequirementMarkerInEditableTextView(
                firstResponder: editor, model: model
            ))
        XCTAssertEqual(editor.string, "Ship 🧭\n- ")
    }

    func testRequirementBackspaceUsesParsedMarkerAfterOvertypeArmClears() async throws {
        let (model, editor) = Self.requirementEditor("Ship 🧭\n- [ ] ")
        defer { model.closeRetainingDraft() }
        model.editorTextDidChange(cursorUTF8Offset: editor.string.utf8.count)
        try await Self.waitForRequirement {
            Self.strings(in: model.attributedDraft, where: { $0.backgroundColor != nil }) == ["[ ]"]
        }
        model.cancelRequirementMarkerOvertype()
        XCTAssertTrue(
            CapturePanelController.deleteRequirementMarkerInEditableTextView(
                firstResponder: editor, model: model
            ))
        XCTAssertEqual(editor.string, "Ship 🧭\n- ")
    }

    private static func requirementEditor(_ draft: String) -> (CapturePanelModel, NSTextView) {
        let fakeBob = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-bob")
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: fakeBob.path,
                environment: [
                    "HOME": "/tmp", "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_PARSE_FIXTURE": "capture-parse-requirement-marker.json",
                ]
            ),
            debounceNanoseconds: 0
        )
        let editor = NSTextView()
        editor.isEditable = true
        editor.string = draft
        editor.setSelectedRange(NSRange(location: (draft as NSString).length, length: 0))
        model.plainDraft = draft
        model.applyNativeRewriteEdit = { edit in
            CapturePanelController.applySeparatorToggleInEditableTextView(
                edit, firstResponder: editor)
        }
        return (model, editor)
    }

    private static func waitForRequirement(_ condition: @MainActor () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTFail("Timed out waiting for requirement editor")
    }

    private static func parse(draft: String, spans: [CaptureSpan]) -> CaptureParseResponse {
        CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: draft,
            body: draft,
            mode: "incomplete",
            spans: spans
        )
    }

    private static func setAttributes(
        on text: inout AttributedString,
        start: Int,
        end: Int,
        update: (inout AttributeContainer) -> Void
    ) throws {
        let range = try XCTUnwrap(stringRange(in: String(text.characters), start: start, end: end))
        guard let lower = AttributedString.Index(range.lowerBound, within: text),
              let upper = AttributedString.Index(range.upperBound, within: text)
        else {
            XCTFail("Unable to map byte range into attributed text")
            return
        }
        var attributes = AttributeContainer()
        update(&attributes)
        text[lower..<upper].mergeAttributes(attributes)
    }

    private static func strings(
        in text: AttributedString,
        where predicate: (AttributeContainer) -> Bool
    ) -> [String] {
        text.runs.compactMap { run in
            guard predicate(run.attributes) else {
                return nil
            }
            return String(text[run.range].characters)
        }
    }

    private static func foregroundColor(
        in text: AttributedString,
        start: Int,
        end: Int
    ) throws -> NSColor {
        let range = try XCTUnwrap(stringRange(in: String(text.characters), start: start, end: end))
        let lower = try XCTUnwrap(AttributedString.Index(range.lowerBound, within: text))
        let run = try XCTUnwrap(text.runs.first(where: { $0.range.contains(lower) }))
        let color = try XCTUnwrap(run.foregroundColor)
        return NSColor(color)
    }

    private static func isClearForeground(_ run: AttributeContainer) -> Bool {
        run.foregroundColor.map { NSColor($0).alphaComponent == 0 } ?? false
    }
}
