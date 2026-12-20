import AppKit
import CaptureCore
import SwiftUI

extension CaptureEditorPalette {
    static func saseColor(for token: SaseLspToken, palette: [String]) -> Color {
        let color: Color
        switch token.type {
        case "namespace": color = .indigo
        case "string": color = .green
        case "number": color = .orange
        case "type": color = .teal
        case "function": color = .blue
        case "macro": color = .purple
        case "parameter": color = .mint
        case "operator": color = .secondary
        case "keyword": color = .pink
        case "saseProjectTag":
            if let index = token.accentIndex, (0..<18).contains(index),
                palette.indices.contains(index), let accent = Color(pomodoroHomeHex: palette[index])
            {
                color = accent
            } else {
                color = .accentColor
            }
        default: color = Self.color(for: .saseBlockPayload)
        }
        let dim = token.modifiers.contains { ["disabled", "unknown", "deprecated"].contains($0) }
        return dim ? color.opacity(0.5) : color
    }
}

extension SaseLspStore {
    func diagnostic(at caret: Int) -> String? {
        for recipe in recipes.values {
            for diagnostic in recipe.diagnostics {
                let ranges = recipe.payload.draftRanges(for: diagnostic.range)
                if ranges.contains(where: { ($0.location...NSMaxRange($0)).contains(caret) }) {
                    return diagnostic.message
                }
            }
        }
        return nil
    }

    /// Run inside Capture's existing selection-preserving attribute transform.
    func paint(_ text: inout AttributedString, draft: String) {
        guard recipes.values.contains(where: { $0.overlay != nil || !$0.diagnostics.isEmpty })
        else { return }
        let interval = CaptureSignpost.begin(CaptureSignpost.saseLspPaint)
        defer { CaptureSignpost.end(interval) }
        for recipe in recipes.values {
            let payload = recipe.payload
            for (range, token) in recipe.overlay?.draftTokens(in: payload) ?? [] {
                guard let source = Range(range, in: draft),
                    let target = Range(source, in: text)
                else { continue }
                text[target].foregroundColor = CaptureEditorPalette.saseColor(
                    for: token, palette: palette)
            }
            for diagnostic in recipe.diagnostics {
                for range in payload.draftRanges(for: diagnostic.range) where range.length > 0 {
                    guard let source = Range(range, in: draft),
                        let target = Range(source, in: text)
                    else { continue }
                    text[target].underlineStyle = NSUnderlineStyle([.single, .patternDot])
                    text[target].underlineColor =
                        diagnostic.severity == 1
                        ? NSColor.systemRed : NSColor.systemOrange
                }
            }
        }
    }
}
