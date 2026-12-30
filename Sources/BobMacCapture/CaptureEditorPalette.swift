import AppKit
import CaptureCore
import SwiftUI

/// The single source of truth for capture-marker and wikilink semantic colors. Both editor
/// highlighting (`CapturePanelModel.applyHighlighting`) and completion-row accents
/// (`CompletionRow`) resolve a `CaptureSemanticCategory` through this palette so the two
/// surfaces can never drift into inconsistent colors for the same syntax.
///
/// Colors are all adaptive system colors (`Color.accentColor`, `.secondary`, and the fixed
/// semantic hues already used elsewhere in the app) so they carry correct contrast in light,
/// dark, and increased-contrast appearances without bespoke handling here.
enum CaptureEditorPalette {
    private static let templateSlotColors: [Color] = [
        .orange, .teal, .pink, .green, .purple, .brown,
    ]

    static func templateSlotColor(field: Int) -> Color {
        let index = ((field % templateSlotColors.count) + templateSlotColors.count)
            % templateSlotColors.count
        return templateSlotColors[index]
    }

    /// Status glyph and color for a capture picker row, so the card and any
    /// future surface share one mapping.
    static func taskStatus(_ status: CapturePickerTaskStatus) -> (symbol: String, color: Color) {
        switch status {
        case .inProgress:
            return ("circle.lefthalf.filled", .orange)
        case .next:
            return ("circle.inset.filled", .blue)
        case .todo:
            return ("circle", .secondary)
        case .blocked:
            return ("pause.circle", .secondary)
        case .done:
            return ("checkmark.circle", .green)
        case .canceled:
            return ("xmark.circle", .secondary)
        case .other:
            return ("circle.dashed", .secondary)
        }
    }

    /// Checkbox-symbol tint for a Pomodoro block headline, next to
    /// `taskStatus`: done reads green, in-progress orange, next blue, an
    /// empty box tertiary, and anything else secondary.
    static func checkboxSymbolColor(_ symbol: Character) -> Color {
        switch symbol {
        case "x":
            return .green
        case "/":
            return .orange
        case "*":
            return .blue
        case " ":
            // `Color.tertiary` is a shape style, not a color.
            return Color(nsColor: .tertiaryLabelColor)
        default:
            return .secondary
        }
    }

    /// Behind the word that the spelling strip is fixing.
    static func spellingWash(increaseContrast: Bool) -> Color {
        Color(nsColor: .systemRed).opacity(increaseContrast ? 0.34 : 0.18)
    }

    /// The soft manila wash behind every span of a sealed project-note marker
    /// (`@cash^goog-exit@`, `@cash:goog-exit@`). The spans are contiguous across
    /// the marker, so the per-span washes read as one chip. Increase Contrast
    /// raises the alpha so the chip survives the stronger system contrast.
    static func projectNoteWash(increaseContrast: Bool) -> Color {
        Color(nsColor: .systemBrown).opacity(increaseContrast ? 0.26 : 0.16)
    }

    /// Native chip on the real `[ ]` bytes; the trailing space stays unwashed.
    static func requirementWash(increaseContrast: Bool) -> Color {
        Color.teal.opacity(increaseContrast ? 0.28 : 0.16)
    }

    /// Capsule wash behind a complete `draft_ref` tail (`-` or `^id`), on the
    /// hue of the sigil before it, so a reference into this capture reads
    /// apart from a vault target.
    static func draftRefWash(
        _ category: CaptureSemanticCategory,
        increaseContrast: Bool
    ) -> Color {
        color(for: category).opacity(increaseContrast ? 0.24 : 0.13)
    }

    /// Drawer header ink in the preview pane: the section purple, muted to
    /// secondary while Bob reports the drawer empty. Removed rows dim
    /// through the card's own strike-and-dim instead. Never derives task
    /// type or state from Markdown; the annotation alone picks this color.
    static func drawerHeaderColor(empty: Bool) -> Color {
        empty ? .secondary : color(for: .section)
    }

    /// Ink for a `%o:<tag>` name: Bob's tag hue in the current appearance,
    /// or muted secondary ink when Bob sends none (`off`, `hide`, personal
    /// tags). The editor and the TAGS menu share it.
    static func taskTagColor(hue: PomodoroHomeHue?) -> Color {
        Color(nsColor: taskTagInk(hue: hue))
    }

    /// The same ink for AppKit drawing.
    static func taskTagInk(hue: PomodoroHomeHue?) -> NSColor {
        guard let hue, hue.lightHex != nil || hue.darkHex != nil else {
            return .secondaryLabelColor
        }
        return NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = dark ? (hue.darkHex ?? hue.lightHex) : (hue.lightHex ?? hue.darkHex)
            return hex.flatMap(NSColor.init(pomodoroHomeHex:)) ?? .secondaryLabelColor
        }
    }

    /// Contrast-safe ink for a task mark's `@machine` text: derived from
    /// `taskTagInk(hue:)`'s `PomodoroHomeHue` hexes and adjusted only as far
    /// as needed to hold 4.5:1 (6.0:1 with Increase Contrast) across plain,
    /// Now-card, and `needs_you` capsule grounds.
    static func taskMarkHueColor(
        hue: PomodoroHomeHue?,
        scheme: ColorScheme,
        contrast: ColorSchemeContrast
    ) -> Color {
        let dark = scheme == .dark
        let increased = contrast == .increased
        if let hue,
            let hex = TaskMarkTone.machineInkHex(
                for: hue,
                dark: dark,
                increasedContrast: increased
            ),
            let color = Color(pomodoroHomeHex: hex)
        {
            return color
        }
        return Color(
            pomodoroHomeHex: TaskMarkTone.quietTextHex(
                dark: dark,
                increasedContrast: increased
            )
        ) ?? .secondary
    }

    /// Contrast-safe glyph or pip ink for a `CaptureTaskMarkTone`.
    static func taskMarkGlyphColor(
        tone: CaptureTaskMarkTone?,
        scheme: ColorScheme,
        contrast: ColorSchemeContrast
    ) -> Color {
        let hex = TaskMarkTone.glyphHex(
            for: tone,
            dark: scheme == .dark,
            increasedContrast: contrast == .increased
        )
        return Color(pomodoroHomeHex: hex) ?? .secondary
    }

    /// Contrast-safe amber ink for `text_warning: true` (unknown machine).
    static func taskMarkWarningTextColor(
        scheme: ColorScheme,
        contrast: ColorSchemeContrast
    ) -> Color {
        let hex = TaskMarkTone.warningTextHex(
            dark: scheme == .dark,
            increasedContrast: contrast == .increased
        )
        return Color(pomodoroHomeHex: hex) ?? .orange
    }

    /// Contrast-safe quiet text ink for plain, pill, and dashed task marks.
    static func taskMarkQuietTextColor(
        scheme: ColorScheme,
        contrast: ColorSchemeContrast
    ) -> Color {
        let hex = TaskMarkTone.quietTextHex(
            dark: scheme == .dark,
            increasedContrast: contrast == .increased
        )
        return Color(pomodoroHomeHex: hex) ?? .secondary
    }

    static func color(for category: CaptureSemanticCategory) -> Color {
        switch category {
        case .route:
            return .accentColor
        case .section:
            return .purple
        case .blockID:
            return .indigo
        case .schedule:
            return .green
        case .priority:
            return .orange
        case .fresh:
            // Reviewed Next / keep family: the same blue as `[*]` Next.
            return .blue
        case .saseBlockPayload:
            return Color.teal.opacity(0.8)
        case .taskTagSigil:
            // `%o:` recedes behind the tag name it introduces: the
            // directive teal at reduced strength.
            return Color.teal.opacity(0.6)
        case .taskTag(let hue), .saseMachine(let hue):
            return taskTagColor(hue: hue)
        case .directive:
            return .teal
        case .requirementMarker:
            return .teal
        case .wikilinkDelimiter:
            return .secondary
        case .wikilinkTarget:
            return .accentColor
        case .wikilinkHeading:
            return .purple
        case .wikilinkBlock:
            return .indigo
        case .wikilinkAlias:
            return .teal
        case .interactivePlaceholder:
            return .secondary
        case .explicitToggle:
            return .yellow
        case .projectNoteName, .projectNoteSeal:
            // Brown reads as a manila folder: a new project note. It is the
            // one system hue the editor has not already given a role.
            return .brown
        case .projectNoteOfferSeal:
            // The Pull-In card's "will be linked" green: a choice card follows.
            return .green
        case .blockedTaskSigil:
            return .teal
        case .relationSigil:
            return .mint
        case .relationLabel:
            return .secondary
        case .relationCancelLabel:
            // Cancelled-status family, distinct from muted labels, amber
            // caveats, and SwiftUI error red.
            return Color(nsColor: .systemRed)
        case .relationCompleteLabel:
            // Done-status family, matching the picker's Done glyph and the
            // `!` seal. A distinct role from the `!` sigil's category even
            // though both render green.
            return .green
        case .relationSuccessorLabel:
            // Successor labels remain neutral effects: the relation sigil's
            // mint hue distinguishes them without implying a close.
            return .mint
        case .taskType, .taskTypeMarker:
            return Color(nsColor: .tertiaryLabelColor)
        case .pomodoroStart:
            return .pink
        case .pomodoroPastSegment:
            // Timeline placement is a Pomodoro-family span, distinct from
            // the gray task-drop suffix that also uses `~`.
            return .teal
        case .pomodoroPastRepair:
            // Amber repair warning for `x=!`: distinct from the close-selection
            // `!` green and the session pink, with light/dark coverage from
            // the system yellow.
            return .yellow
        case .pomodoroCloseInProgress:
            return .orange
        case .pomodoroClosePark:
            return .teal
        case .pomodoroCloseComplete:
            return .green
        case .pomodoroCloseDrop:
            return .gray
        case .pomodoroCloseLog:
            return .cyan
        case .pomodoroStartDrop:
            return .gray
        case .link:
            return Color(nsColor: .linkColor)
        case .recordRoute:
            return .accentColor
        case .recordStem:
            return .indigo
        case .recordFieldKey:
            return Color(nsColor: .tertiaryLabelColor)
        case .recordFieldValue:
            return .primary
        case .recordRef:
            return Color(nsColor: .linkColor)
        case .templateSlot(let field):
            return templateSlotColor(field: field)
        case .neutral:
            return .primary
        }
    }

    /// Soft chip wash behind a `record_route` span. The type emoji is a
    /// presentation overlay at the route-start glyph and is never inserted
    /// into the draft. Increase Contrast raises the alpha so the chip survives.
    static func recordRouteWash(increaseContrast: Bool) -> Color {
        Color.accentColor.opacity(increaseContrast ? 0.28 : 0.16)
    }

    /// Value tint from Bob's field state. Color is supplemental to the
    /// persistent state text on the card. Unknown states stay neutral.
    static func recordFieldValueColor(state: String, increaseContrast: Bool = false) -> Color {
        switch state {
        case "invalid":
            return Color(nsColor: .systemRed)
        case "missing":
            return increaseContrast ? .primary : .secondary
        case "default":
            return .teal
        case "set":
            // Done-status family. Accent is the record-route chip, so set
            // values must stay a distinct hue or they paint as route text.
            return .green
        default:
            return .primary
        }
    }

    /// Ink for a `record_ref` span from Bob's resolution state. Color is
    /// supplemental; spans without a state stay neutral.
    static func recordRefColor(state: String?, increaseContrast: Bool = false) -> Color {
        switch state {
        case "resolved":
            return Color(nsColor: .linkColor)
        case "unknown", "self", "ambiguous", "in_title", "unsupported", "cross_album":
            return increaseContrast ? Color(nsColor: .systemRed) : Color(nsColor: .systemOrange)
        default:
            return .primary
        }
    }
}
