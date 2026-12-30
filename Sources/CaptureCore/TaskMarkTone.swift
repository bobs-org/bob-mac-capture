import Foundation

/// Pinned sRGB colors and contrast-safe hue mixing for task marks
/// (`docs/task-link-marks.md#capture-panel`).
///
/// Every glyph tone clears 3:1 contrast and every text ink clears 4.5:1 across
/// light, dark, Now-card pink tint, the `needs_you` 14% accent capsule, and
/// Increase Contrast. Machine-tag inks start from `PomodoroHomeHue`'s exact
/// palette (`CaptureEditorPalette.taskTagInk(hue:)`) and mix toward black
/// (light) or white (dark) only as far as needed to hold 4.5:1, matching
/// Obsidian's `.bob-agent-machine-tag` contrast rule.
public enum TaskMarkTone {
    /// Capsule fill behind `needs_you` (`style: "pill"` with a tone).
    public static let pillFillOpacity: Double = 0.14
    public static let pillFillOpacityIncreasedContrast: Double = 0.22
    public static let dashedStrokeOpacity: Double = 0.55
    public static let dashedStrokeOpacityIncreasedContrast: Double = 0.80

    /// Glyph and pip ink hex for `tone` (nil or unknown uses quiet ink).
    public static func glyphHex(
        for tone: CaptureTaskMarkTone?,
        dark: Bool,
        increasedContrast: Bool
    ) -> String {
        switch (tone, dark, increasedContrast) {
        case (.accent, false, false): return "#0060DF"
        case (.accent, true, false): return "#4DA3FF"
        case (.accent, false, true): return "#0047AB"
        case (.accent, true, true): return "#7DBEFF"

        case (.good, false, false): return "#1F7A36"
        case (.good, true, false): return "#32D75B"
        case (.good, false, true): return "#155D27"
        case (.good, true, true): return "#5EE67E"

        case (.warn, false, false): return "#B25000"
        case (.warn, true, false): return "#FF9F0A"
        case (.warn, false, true): return "#8A3C00"
        case (.warn, true, true): return "#FFB84D"

        case (.bad, false, false): return "#C91F2C"
        case (.bad, true, false): return "#FF5A52"
        case (.bad, false, true): return "#9E0F1B"
        case (.bad, true, true): return "#FF847D"

        case (nil, false, false), (.other, false, false): return "#59595E"
        case (nil, true, false), (.other, true, false): return "#A1A1A6"
        case (nil, false, true), (.other, false, true): return "#3A3A3C"
        case (nil, true, true), (.other, true, true): return "#C7C7CC"
        }
    }

    /// Amber text ink for `text_warning: true` (unknown machine `@zeus`).
    public static func warningTextHex(dark: Bool, increasedContrast: Bool) -> String {
        switch (dark, increasedContrast) {
        case (false, false): return "#8F3D00"
        case (true, false): return "#F5A24C"
        case (false, true): return "#632800"
        case (true, true): return "#FFC578"
        }
    }

    /// Quiet text ink for plain, pill, and dashed marks without a hue.
    public static func quietTextHex(dark: Bool, increasedContrast: Bool) -> String {
        switch (dark, increasedContrast) {
        case (false, false): return "#4A4A4F"
        case (true, false): return "#AEAEB2"
        case (false, true): return "#2C2C2E"
        case (true, true): return "#D1D1D6"
        }
    }

    /// Text ink for a `@machine` hue: starts from `PomodoroHomeHue`'s exact
    /// light/dark hex (`taskTagInk(hue:)`) and blends toward black/white only
    /// as needed to reach 4.5:1 (6.0:1 with Increase Contrast) across plain,
    /// Now-card, and `needs_you` capsule grounds. Nil for an unknown hue.
    public static func machineInkHex(
        for hue: PomodoroHomeHue,
        dark: Bool,
        increasedContrast: Bool
    ) -> String? {
        guard let baseHex = dark ? (hue.darkHex ?? hue.lightHex) : (hue.lightHex ?? hue.darkHex),
            let base = parseRGB(baseHex)
        else {
            return nil
        }
        let target: RGB = dark ? (1, 1, 1) : (0, 0, 0)
        let grounds = panelGrounds(dark: dark, increasedContrast: increasedContrast)
        let minimum = increasedContrast ? 6.0 : 4.5
        for percent in stride(from: 100, through: 0, by: -1) {
            let candidate = blend(base, over: target, opacity: Double(percent) / 100)
            if grounds.allSatisfy({ contrastRatio(candidate, $0) >= minimum }) {
                return formatRGB(candidate)
            }
        }
        return formatRGB(target)
    }

    // MARK: - WCAG 2.1 luminance & grounds

    typealias RGB = (r: Double, g: Double, b: Double)

    static func panelGrounds(dark: Bool, increasedContrast: Bool) -> [RGB] {
        let nowOpacity = increasedContrast ? 0.12 : 0.06
        let pillOpacity = increasedContrast ? pillFillOpacityIncreasedContrast : pillFillOpacity
        if dark {
            let base = (0.118, 0.118, 0.118)  // #1E1E1E
            let pure = (0.0, 0.0, 0.0)  // #000000
            let pink = parseRGB("#FF375F") ?? (1, 0.216, 0.373)
            let accentHex = glyphHex(
                for: .accent,
                dark: true,
                increasedContrast: increasedContrast
            )
            let accent = parseRGB(accentHex) ?? (0.302, 0.639, 1.0)
            let nowCard = blend(pink, over: base, opacity: nowOpacity)
            let pill = blend(accent, over: base, opacity: pillOpacity)
            let pillOnNow = blend(accent, over: nowCard, opacity: pillOpacity)
            return [pure, base, nowCard, pill, pillOnNow]
        } else {
            let base = (0.961, 0.961, 0.961)  // #F5F5F5
            let pure = (1.0, 1.0, 1.0)  // #FFFFFF
            let pink = parseRGB("#FF2D55") ?? (1, 0.176, 0.333)
            let accentHex = glyphHex(
                for: .accent,
                dark: false,
                increasedContrast: increasedContrast
            )
            let accent = parseRGB(accentHex) ?? (0.0, 0.376, 0.875)
            let nowCard = blend(pink, over: base, opacity: nowOpacity)
            let pill = blend(accent, over: base, opacity: pillOpacity)
            let pillOnNow = blend(accent, over: nowCard, opacity: pillOpacity)
            return [pure, base, nowCard, pill, pillOnNow]
        }
    }

    static func parseRGB(_ hex: String) -> RGB? {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else {
            return nil
        }
        return (
            Double((value >> 16) & 0xFF) / 255,
            Double((value >> 8) & 0xFF) / 255,
            Double(value & 0xFF) / 255
        )
    }

    static func formatRGB(_ rgb: RGB) -> String {
        let r = Int((rgb.r * 255).rounded())
        let g = Int((rgb.g * 255).rounded())
        let b = Int((rgb.b * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    static func blend(_ top: RGB, over base: RGB, opacity: Double) -> RGB {
        (
            top.r * opacity + base.r * (1 - opacity),
            top.g * opacity + base.g * (1 - opacity),
            top.b * opacity + base.b * (1 - opacity)
        )
    }

    static func relativeLuminance(_ rgb: RGB) -> Double {
        func linear(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(rgb.r) + 0.7152 * linear(rgb.g) + 0.0722 * linear(rgb.b)
    }

    static func contrastRatio(_ a: RGB, _ b: RGB) -> Double {
        let l1 = relativeLuminance(a)
        let l2 = relativeLuminance(b)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }
}
