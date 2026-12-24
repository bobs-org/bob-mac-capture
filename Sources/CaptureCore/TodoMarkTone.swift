import Foundation

/// Obsidian's TODO colors, pinned as sRGB hex. They are the defaults of
/// `--bob-todo-bg`, `--bob-todo-ink`, and `--bob-todo-body` in bob-plugins'
/// `plugins/bob-ledger-tools/styles.css`; change them there first. Navy on
/// gold holds more than 11:1 over any panel, so the header and the pill look
/// the same in light, in dark, and with Increase Contrast.
public enum TodoMarkTone {
    /// Behind the header and the pill.
    public static let backgroundHex = "#FFD700"
    /// Ink on that gold.
    public static let inkHex = "#00005F"
    /// The text after a header, on a light panel.
    public static let lightBodyHex = "#8A5200"
    /// The text after a header, on a dark panel.
    public static let darkBodyHex = "#E8B765"
    /// The gold left behind a header in a closed task.
    public static let fadedBackgroundOpacity: Double = 0.24
}
