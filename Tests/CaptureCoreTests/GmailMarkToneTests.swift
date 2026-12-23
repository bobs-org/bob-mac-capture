import XCTest

@testable import CaptureCore

final class GmailMarkToneTests: XCTestCase {
    private let kinds: [CaptureAgendaGmailMark.Kind] = [.news, .due]

    func testHexesArePinned() {
        XCTAssertEqual(kinds.map(GmailMarkTone.lightInkHex(for:)), ["#AC2F39", "#A53F00"])
        XCTAssertEqual(kinds.map(GmailMarkTone.darkInkHex(for:)), ["#FF8A85", "#F5A24C"])
        XCTAssertEqual(
            kinds.map(GmailMarkTone.increasedContrastLightInkHex(for:)), ["#900E24", "#8B2500"])
        XCTAssertEqual(
            kinds.map(GmailMarkTone.increasedContrastDarkInkHex(for:)), ["#FFA49D", "#FFBC67"])
        XCTAssertEqual(kinds.map(GmailMarkTone.surface(for:)), [.red, .orange])
    }

    func testOpacitiesFollowTheVisualSpec() {
        XCTAssertEqual(GmailMarkTone.newsFillOpacityLight, 0.15, accuracy: 0.001)
        XCTAssertEqual(GmailMarkTone.newsFillOpacityDark, 0.20, accuracy: 0.001)
        XCTAssertEqual(GmailMarkTone.newsFillOpacityIncreasedContrast, 0.28, accuracy: 0.001)
        XCTAssertEqual(GmailMarkTone.newsStrokeOpacity, 0.30, accuracy: 0.001)
        XCTAssertEqual(GmailMarkTone.dueStrokeOpacity, 0.45, accuracy: 0.001)
        // Increase Contrast borders match the Keep mark beside them.
        XCTAssertEqual(
            GmailMarkTone.increasedContrastStrokeOpacity,
            KeepMarkTone.increasedContrastStrokeOpacity, accuracy: 0.001)
    }

    /// Each ink against what is behind it: the red one sits on its own wash,
    /// the orange one straight on the panel.
    func testInksHoldFourPointFiveToOneOverTheirCapsules() {
        for kind in kinds {
            let surface = GmailMarkTone.surface(for: kind)
            let isNews = kind == .news
            let cases: [(ink: String, hue: String, fill: Double, panels: [String])] = [
                (
                    GmailMarkTone.lightInkHex(for: kind), surface.lightHex,
                    GmailMarkTone.newsFillOpacityLight, ["#FFFFFF", "#F5F5F5"]
                ),
                (
                    GmailMarkTone.darkInkHex(for: kind), surface.darkHex,
                    GmailMarkTone.newsFillOpacityDark, ["#000000", "#1E1E1E"]
                ),
                (
                    GmailMarkTone.increasedContrastLightInkHex(for: kind), surface.lightHex,
                    GmailMarkTone.newsFillOpacityIncreasedContrast, ["#FFFFFF", "#F5F5F5"]
                ),
                (
                    GmailMarkTone.increasedContrastDarkInkHex(for: kind), surface.darkHex,
                    GmailMarkTone.newsFillOpacityIncreasedContrast, ["#000000", "#1E1E1E"]
                ),
            ]
            for (ink, hue, fill, panels) in cases {
                for panel in panels {
                    let behind = blend(
                        channels(hue), over: channels(panel), opacity: isNews ? fill : 0)
                    XCTAssertGreaterThanOrEqual(
                        contrast(channels(ink), behind), 4.5, "\(kind) \(ink) on \(panel)")
                }
            }
        }
    }

    // MARK: - WCAG relative luminance

    private func channels(_ hex: String) -> [Double] {
        let digits = hex.dropFirst()
        XCTAssertEqual(digits.count, 6, "expected sRGB hex")
        let value = UInt32(digits, radix: 16) ?? 0
        return [16, 8, 0].map { Double((value >> $0) & 0xFF) / 255 }
    }

    private func blend(_ top: [Double], over base: [Double], opacity: Double) -> [Double] {
        zip(top, base).map { $0 * opacity + $1 * (1 - opacity) }
    }

    private func contrast(_ a: [Double], _ b: [Double]) -> Double {
        let (l1, l2) = (luminance(a), luminance(b))
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    private func luminance(_ channels: [Double]) -> Double {
        let linear = channels.map {
            $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
}
