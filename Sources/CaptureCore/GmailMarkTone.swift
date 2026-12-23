import Foundation

/// Red and orange for the Gmail marks, pinned as sRGB hex. The inks come
/// from Obsidian's `.bob-gmail-tasks` rule applied to its default
/// `--color-red` and `--color-orange`. The fill and border are those hues
/// themselves (`WorkBadgeTone`): a solid red wash for new or replied, and a
/// dashed orange outline with no wash for due again. Each ink holds at least
/// 4.5:1 over its capsule in both appearances. Increase Contrast deepens the
/// ink, raises the fill, and strokes with `Color.primary`, as the Keep mark
/// does.
public enum GmailMarkTone {
    /// Ink on a light panel.
    public static func lightInkHex(for kind: CaptureAgendaGmailMark.Kind) -> String {
        kind == .news ? "#AC2F39" : "#A53F00"
    }

    /// Ink on a dark panel.
    public static func darkInkHex(for kind: CaptureAgendaGmailMark.Kind) -> String {
        kind == .news ? "#FF8A85" : "#F5A24C"
    }

    /// Ink with Increase Contrast on a light panel.
    public static func increasedContrastLightInkHex(
        for kind: CaptureAgendaGmailMark.Kind
    ) -> String {
        kind == .news ? "#900E24" : "#8B2500"
    }

    /// Ink with Increase Contrast on a dark panel.
    public static func increasedContrastDarkInkHex(
        for kind: CaptureAgendaGmailMark.Kind
    ) -> String {
        kind == .news ? "#FFA49D" : "#FFBC67"
    }

    /// The hue behind the capsule's fill and border.
    public static func surface(for kind: CaptureAgendaGmailMark.Kind) -> WorkBadgeTone {
        kind == .news ? .red : .orange
    }

    /// New-or-replied fill opacity on a light panel.
    public static let newsFillOpacityLight: Double = 0.15
    /// New-or-replied fill opacity on a dark panel.
    public static let newsFillOpacityDark: Double = 0.20
    /// New-or-replied fill opacity with Increase Contrast.
    public static let newsFillOpacityIncreasedContrast: Double = 0.28
    /// New-or-replied solid 1 pt border opacity.
    public static let newsStrokeOpacity: Double = 0.30
    /// Due-again dashed 1 pt border opacity.
    public static let dueStrokeOpacity: Double = 0.45
    /// Increase Contrast border opacity with `Color.primary`.
    public static let increasedContrastStrokeOpacity: Double = 0.35
}
