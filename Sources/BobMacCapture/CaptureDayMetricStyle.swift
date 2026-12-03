import CaptureCore
import SwiftUI

/// Shared typography and ink for the two settled day scores: green marks
/// Worked time, and red marks counted Gap Time.
enum CaptureDayMetricStyle {
    static let figureFont = Font.system(.callout, design: .rounded, weight: .bold)
        .monospacedDigit()
    static let labelFont = Font.caption.weight(.medium)

    static func ink(
        _ tone: CaptureDayMetricTone,
        scheme: ColorScheme,
        contrast: ColorSchemeContrast
    ) -> Color {
        guard tone != .neutral else {
            return .primary
        }

        let hex: String
        switch (tone, scheme, contrast) {
        case (.worked, .dark, .increased):
            hex = "#30DB5B"
        case (.worked, .dark, _):
            hex = "#30D158"
        case (.worked, _, _):
            hex = "#248A3D"
        case (.gaps, .dark, .increased):
            hex = "#FF6961"
        case (.gaps, .dark, _):
            hex = "#FF453A"
        case (.gaps, _, _):
            hex = "#D70015"
        case (.neutral, _, _):
            return .primary
        }
        return Color(pomodoroHomeHex: hex) ?? .primary
    }
}
