import Foundation

/// Gold for the Keep mark, pinned as sRGB hex. The text ink is
/// derived from the footer's `--bob-keep-ink` (oklch L 0.52 light /
/// 0.80 dark, chroma at most 0.16, on Obsidian's yellow hue). The
/// capsule surface and border are Obsidian yellow itself at the
/// footer's translucencies (17% fill, 30% fresh hairline, 45% stale
/// dashed), so the fresh pill reads as a light yellow tint with dark
/// gold text like the footer. The count ink holds at least 4.5:1
/// against the panel's thin material in both appearances. Increase
/// Contrast deepens the ink, raises the fill to about 28%, and
/// strokes with `Color.primary` at 35%, as the walk dots do.
public enum KeepMarkTone {
    /// Ink on a light panel.
    public static let lightInkHex = "#7A6200"
    /// Ink on a dark panel.
    public static let darkInkHex = "#E8C547"
    /// Yellow capsule surface on a light panel (footer's yellow tint).
    public static let lightSurfaceHex = "#E8C547"
    /// Yellow capsule surface on a dark panel (same yellow as light).
    public static let darkSurfaceHex = "#E8C547"
    /// Ink with Increase Contrast on a light panel.
    public static let increasedContrastLightInkHex = "#5C4A00"
    /// Ink with Increase Contrast on a dark panel.
    public static let increasedContrastDarkInkHex = "#FFE27A"

    /// Fresh fill opacity on a light panel (about 17%).
    public static let freshFillOpacityLight: Double = 0.17
    /// Fresh fill opacity on a dark panel (about 22%).
    public static let freshFillOpacityDark: Double = 0.22
    /// Fresh fill opacity with Increase Contrast (about 28%).
    public static let freshFillOpacityIncreasedContrast: Double = 0.28
    /// Fresh 1 pt hairline opacity (about 30%).
    public static let freshStrokeOpacity: Double = 0.30
    /// Stale/signin dashed 1 pt stroke opacity in the gold (about 45%).
    public static let staleStrokeOpacity: Double = 0.45
    /// Increase Contrast stroke opacity with `Color.primary` (35%).
    public static let increasedContrastStrokeOpacity: Double = 0.35
}
