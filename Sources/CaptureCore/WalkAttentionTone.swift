import Foundation

/// Tier hues for the walk attention marks. Mirrors the Obsidian
/// `data-attention-tier` CSS on the default palette (nav's bracket-mode
/// indicator), so the idle agenda's `s`/`t`/`w`/`a`/`b` dots match the selector.
/// Vault CSS-snippet overrides are not mirrored: bob reports the tier and
/// the app paints the stock hue. `needs_you` is the accent color itself,
/// which has no fixed hex: it returns nil like an unknown tier, and the
/// view paints the system accent for nil. `in_review` is the `s` walk's REVIEW
/// group, blue like its rows; `review` is the `a` walk's own green tier.
public enum WalkAttentionTone {
    /// Light-mode hex for a walks tier, or nil for the accent color.
    public static func lightHex(for tier: String) -> String? {
        switch tier {
        case "pre": return "#00bfbc"
        case "gmail": return WorkBadgeTone.red.lightHex
        case "new": return WorkBadgeTone.red.lightHex
        case "projects": return "#7852ee"
        case "in_review": return WorkBadgeTone.blue.lightHex
        case "ref": return "#00bfbc"
        case "pending": return WorkBadgeTone.yellow.lightHex
        case "next": return WorkBadgeTone.green.lightHex
        case "recurring": return "#d53984"
        case "tickler": return WorkBadgeTone.blue.lightHex
        case "over": return WorkBadgeTone.red.lightHex
        case "needs_you": return nil
        case "failed": return WorkBadgeTone.red.lightHex
        case "review": return WorkBadgeTone.green.lightHex
        case "waiting": return WorkBadgeTone.orange.lightHex
        case "rotten": return WorkBadgeTone.orange.lightHex
        case "post": return "#00bfbc"
        default: return nil
        }
    }

    /// Dark-mode hex for a walks tier, or nil for the accent color.
    public static func darkHex(for tier: String) -> String? {
        switch tier {
        case "pre": return "#53dfdd"
        case "gmail": return WorkBadgeTone.red.darkHex
        case "new": return WorkBadgeTone.red.darkHex
        case "projects": return "#a882ff"
        case "in_review": return WorkBadgeTone.blue.darkHex
        case "ref": return "#53dfdd"
        case "pending": return WorkBadgeTone.yellow.darkHex
        case "next": return WorkBadgeTone.green.darkHex
        case "recurring": return "#fa99cd"
        case "tickler": return WorkBadgeTone.blue.darkHex
        case "over": return WorkBadgeTone.red.darkHex
        case "needs_you": return nil
        case "failed": return WorkBadgeTone.red.darkHex
        case "review": return WorkBadgeTone.green.darkHex
        case "waiting": return WorkBadgeTone.orange.darkHex
        case "rotten": return WorkBadgeTone.orange.darkHex
        case "post": return "#53dfdd"
        default: return nil
        }
    }
}
