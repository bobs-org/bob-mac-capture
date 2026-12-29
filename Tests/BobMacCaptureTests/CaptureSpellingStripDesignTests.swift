import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Rendered-image review for the spelling strip: one PNG per state at full and
/// minimum panel widths, in both appearances.
@MainActor
final class CaptureSpellingStripDesignTests: XCTestCase {
    private func strip(
        _ word: String, _ fixes: [String], others: Int = 1
    ) throws -> CaptureSpellingStrip {
        let draft = Array(repeating: word, count: others + 1).joined(separator: " ")
        let length = word.utf8.count
        let typos = validatedSpellingWords(
            in: draft,
            spelling: CaptureSpelling(
                words: (0...others).map { ($0 * (length + 1))..<($0 * (length + 1) + length) }))
        return try XCTUnwrap(
            CaptureSpellingStrip(
                draft: draft, typos: typos, caretUTF8: draft.utf8.count, suggestions: { _ in fixes }
            ))
    }

    func testRenderSpellingStripStatesToPNG() throws {
        var second = try strip("abuot", ["about", "abbot", "abut"])
        second.moveSelection(by: 1)
        var learned = try strip("snipstop", ["snip stop"])
        learned.toggleLearned()
        let states = [
            ("fixes", try strip("abuot", ["about", "abbot", "abut"])),
            ("second", second),
            ("none", try strip("snipstop", [])),
            ("learned", learned),
            (
                "long",
                try strip(
                    "internationalizaton",
                    ["internationalization", "internationalizations", "internationalisation"])
            ),
        ]
        for (name, strip) in states {
            for width in [760, 620] as [CGFloat] {
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    try RenderFixtureWriter.write(
                        CaptureSpellingStripView(strip: strip, onKey: { _ in }).padding(18),
                        name: "spelling-strip-\(name)-\(Int(width))", width: width,
                        appearance: appearance)
                }
            }
        }
    }
}
