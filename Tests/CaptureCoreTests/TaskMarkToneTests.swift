import XCTest

@testable import CaptureCore

/// Contrast proofs for `TaskMarkTone`: every glyph tone clears 3:1 and every
/// text ink (including all 8 `PomodoroHomeHue` machine colors, unknown-machine
/// warning amber, quiet/dashed text, and TODO navy-on-gold) clears 4.5:1 across
/// light, dark, Now-card pink wash, the `needs_you` 14% accent capsule, and
/// Increase Contrast.
final class TaskMarkToneTests: XCTestCase {
    private let allTones: [CaptureTaskMarkTone?] = [nil, .accent, .good, .warn, .bad]
    private let allHues: [PomodoroHomeHue] = [
        .blue, .orange, .aqua, .yellow, .magenta, .green, .violet, .red,
    ]

    func testGlyphTonesHoldThreeToOneContrast() throws {
        for dark in [false, true] {
            for increased in [false, true] {
                let grounds = TaskMarkTone.panelGrounds(dark: dark, increasedContrast: increased)
                for tone in allTones {
                    let hex = TaskMarkTone.glyphHex(
                        for: tone,
                        dark: dark,
                        increasedContrast: increased
                    )
                    let color = try XCTUnwrap(TaskMarkTone.parseRGB(hex), hex)
                    for ground in grounds {
                        XCTAssertGreaterThanOrEqual(
                            TaskMarkTone.contrastRatio(color, ground),
                            3.0,
                            "glyph tone=\(String(describing: tone)) dark=\(dark) hc=\(increased) \(hex)"
                        )
                    }
                }
            }
        }
    }

    func testTextInksHoldFourPointFiveToOneContrast() throws {
        for dark in [false, true] {
            for increased in [false, true] {
                let grounds = TaskMarkTone.panelGrounds(dark: dark, increasedContrast: increased)
                let warningHex = TaskMarkTone.warningTextHex(
                    dark: dark,
                    increasedContrast: increased
                )
                let quietHex = TaskMarkTone.quietTextHex(
                    dark: dark,
                    increasedContrast: increased
                )
                for (name, hex) in [("warning", warningHex), ("quiet", quietHex)] {
                    let color = try XCTUnwrap(TaskMarkTone.parseRGB(hex), hex)
                    for ground in grounds {
                        XCTAssertGreaterThanOrEqual(
                            TaskMarkTone.contrastRatio(color, ground),
                            4.5,
                            "\(name) dark=\(dark) hc=\(increased) \(hex)"
                        )
                    }
                }
                for hue in allHues {
                    let hex = try XCTUnwrap(
                        TaskMarkTone.machineInkHex(
                            for: hue,
                            dark: dark,
                            increasedContrast: increased
                        ),
                        "hue \(hue)"
                    )
                    let color = try XCTUnwrap(TaskMarkTone.parseRGB(hex), hex)
                    for ground in grounds {
                        XCTAssertGreaterThanOrEqual(
                            TaskMarkTone.contrastRatio(color, ground),
                            4.5,
                            "machine hue=\(hue) dark=\(dark) hc=\(increased) \(hex)"
                        )
                    }
                }
            }
        }
    }

    func testUnknownHueReturnsNil() {
        XCTAssertNil(
            TaskMarkTone.machineInkHex(for: .other("mauve"), dark: false, increasedContrast: false)
        )
    }

    func testTodoPillNavyOnGoldHoldsFourPointFiveToOne() throws {
        let ink = try XCTUnwrap(TaskMarkTone.parseRGB(TodoMarkTone.inkHex))
        let bg = try XCTUnwrap(TaskMarkTone.parseRGB(TodoMarkTone.backgroundHex))
        XCTAssertGreaterThanOrEqual(TaskMarkTone.contrastRatio(ink, bg), 4.5)
    }
}
