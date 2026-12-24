import AppKit
import CaptureCore
import SwiftUI

/// How a TODO that Bob marked is painted, shared by the agenda, the live
/// preview, and the draft: `TodoMarkTone`'s colors, and the text styles that go
/// with them.
@available(macOS 26.0, *)
enum TodoMarkPalette {
    static let background = Color(pomodoroHomeHex: TodoMarkTone.backgroundHex) ?? .yellow
    static let ink = Color(pomodoroHomeHex: TodoMarkTone.inkHex) ?? .primary
    /// The warm ink after a header, resolved in the current appearance.
    static let body = Color(
        nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = dark ? TodoMarkTone.darkBodyHex : TodoMarkTone.lightBodyHex
            return NSColor(pomodoroHomeHex: hex) ?? .labelColor
        })

    static func foreground(for part: CaptureTodoPart) -> Color {
        switch part {
        case .header(faded: true), .body(faded: true): .secondary
        case .header(faded: false): ink
        case .body(faded: false): body
        }
    }

    /// The gold behind a header. Text after it has none.
    static func background(for part: CaptureTodoPart) -> Color? {
        switch part {
        case .header(let faded):
            faded ? background.opacity(TodoMarkTone.fadedBackgroundOpacity) : background
        case .body: nil
        }
    }

    /// A header is bold navy on gold and the text after it warm italic. Both
    /// fade in a closed task. `strong` keeps text bold that already was.
    static func attributes(
        for part: CaptureTodoPart, strong: Bool = false
    ) -> AttributeContainer {
        var container = AttributeContainer()
        var intent: InlinePresentationIntent = strong ? .stronglyEmphasized : []
        switch part {
        case .header(let faded): if !faded { intent.insert(.stronglyEmphasized) }
        case .body: intent.insert(.emphasized)
        }
        if !intent.isEmpty {
            container.inlinePresentationIntent = intent
        }
        container.swiftUI.foregroundColor = foreground(for: part)
        container.swiftUI.backgroundColor = background(for: part)
        return container
    }

    /// One staged line with its TODOs painted and the rest left to the caller.
    static func text(_ tokens: [CapturePomodoroLineToken]) -> Text {
        Text(
            tokens.reduce(into: AttributedString()) { line, token in
                line += AttributedString(
                    token.text,
                    attributes: token.paintedTodo.map { attributes(for: $0) }
                        ?? AttributeContainer())
            })
    }
}

/// Obsidian's count pill behind a task's title: `TODO 2`, or `⚠ TODO 2` with
/// a ring on an open `#agent` task. It keeps its full width, so a long title
/// wraps or truncates first. The ring is an overlay and adds no height.
@available(macOS 26.0, *)
struct CaptureTodoPillView: View {
    let pill: CaptureTodoPill
    /// Space before the pill, on top of its row's own spacing.
    var gap: CGFloat = 6

    var body: some View {
        Text(pill.text)
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(TodoMarkPalette.ink)
            .padding(.horizontal, 5)
            .background(TodoMarkPalette.background, in: Capsule())
            .overlay {
                if pill.armed {
                    Capsule()
                        .stroke(.orange, lineWidth: 1.5)
                        .padding(-2)
                }
            }
            .padding(.leading, gap + (pill.armed ? 3 : 0))
            .padding(.trailing, pill.armed ? 3 : 0)
            .fixedSize()
            .layoutPriority(1)
            .accessibilityHidden(true)
    }
}
