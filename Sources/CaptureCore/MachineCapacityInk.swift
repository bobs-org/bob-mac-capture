import Foundation

/// The color of one machine's count: the share of the machine that is free, in the
/// same ten steps as SASE's TUI uses for `cap 20/32` and its usage windows.
///
/// This is a copy. The rule is `_agent_load_value_style` and
/// `_free_capacity_percent` in SASE's
/// `src/sase/ace/tui/widgets/agent_load_indicator.py`, and the colors are
/// `_usage_indicator_palette.py` beside it. When SASE changes either one, change
/// this file and run `Scripts/generate-capacity-color-fixture.py`.
public enum MachineCapacityInk: Equatable, Sendable {
    /// 0 is nearly full and red, 9 is nearly all free and blue.
    case step(Int)
    /// Full, over the limit, or blocked: the number stands on solid red.
    case exhausted
    /// Nothing is known about the machine's free share.
    case neutral

    /// `#rrggbb` in sRGB.
    public struct Colors: Equatable, Sendable {
        public let text: String
        public let background: String
    }

    static let steps = 0...9

    init(tone: MachineCapacityFace.Tone, used: Double?, limit: Double?) {
        switch tone {
        case .blocked:
            self = .exhausted
            return
        case .unknown:
            self = .neutral
            return
        case .room, .noRoom:
            break
        }
        guard let used, let limit, used.isFinite, limit.isFinite, limit > 0 else {
            self = .neutral
            return
        }
        guard Self.rounded(used, places: 2) < Self.rounded(limit, places: 2) else {
            self = .exhausted
            return
        }
        let free = max(0, limit - max(0, used))
        let percent = Self.rounded(free / limit * 100, places: 6)
        let step = (Int(percent.rounded(.down)) - 1) / 10
        self = .step(min(max(step, Self.steps.lowerBound), Self.steps.upperBound))
    }

    /// Rounds the exact binary value, as Python's `round` does. Multiplying first
    /// would turn 11.995, which is stored slightly lower, into 12.
    static func rounded(_ value: Double, places: Int) -> Double {
        Double(String(format: "%.\(places)f", value)) ?? value
    }

    /// The badge for a dark or a light menu bar.
    public func colors(dark: Bool) -> Colors {
        let palette = dark ? Self.darkSteps : Self.lightSteps
        let surface = dark ? "#242830" : "#E0E0E0"
        switch self {
        case .step(let step):
            return Colors(text: palette[step], background: surface)
        case .exhausted:
            return Colors(text: surface, background: palette[0])
        case .neutral:
            return Colors(text: dark ? "#B8C0CC" : "#4B535F", background: surface)
        }
    }

    /// The capture panel's gauge: a bright fill over a tint of the same color.
    public struct Gauge: Equatable, Sendable {
        /// How strongly the small `CAP` is drawn in `onFill` and `onTrack`.
        public static let labelOpacity = 0.85

        public let fill: String
        public let onFill: String
        /// The unfilled part is `fill` at this opacity over the panel.
        public let trackOpacity: Double
        public let onTrack: String
    }

    /// The gauge for a dark or a light panel, or nil when nothing is known.
    ///
    /// Both appearances fill with SASE's dark-theme steps. SASE uses them as text on a
    /// dark surface, but as a fill they are bright enough for near-black text. Only a
    /// full fleet in light mode takes the light theme's deep red, with white text. A full
    /// fleet is one solid color, so its track is the fill itself.
    public func gauge(dark: Bool) -> Gauge? {
        let ink = "#1D1D1F"
        let paper = "#FFFFFF"
        switch self {
        case .step(let step):
            return Gauge(
                fill: Self.darkSteps[step], onFill: ink,
                trackOpacity: dark ? 0.26 : 0.3, onTrack: dark ? paper : ink)
        case .exhausted:
            let text = dark ? ink : paper
            return Gauge(
                fill: dark ? Self.darkSteps[0] : Self.lightSteps[0], onFill: text,
                trackOpacity: 1, onTrack: text)
        case .neutral:
            return nil
        }
    }

    private static let darkSteps = [
        "#FF5F6D", "#FF805F", "#FFA552", "#EBC04F", "#CED44C",
        "#AADC64", "#78DB8D", "#4CD4B0", "#48CCD0", "#65C3ED",
    ]
    private static let lightSteps = [
        "#A22534", "#A03620", "#8C480E", "#775800", "#5F6500",
        "#456C1B", "#206F3C", "#006E56", "#006C6C", "#006381",
    ]
}
