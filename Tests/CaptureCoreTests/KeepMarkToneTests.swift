import XCTest

@testable import CaptureCore

final class KeepMarkToneTests: XCTestCase {
    func testHexesArePinned() {
        XCTAssertEqual(KeepMarkTone.lightInkHex, "#7A6200")
        XCTAssertEqual(KeepMarkTone.darkInkHex, "#E8C547")
        XCTAssertEqual(KeepMarkTone.lightSurfaceHex, "#E8C547")
        XCTAssertEqual(KeepMarkTone.darkSurfaceHex, "#E8C547")
        XCTAssertEqual(
            KeepMarkTone.increasedContrastLightInkHex, "#5C4A00")
        XCTAssertEqual(
            KeepMarkTone.increasedContrastDarkInkHex, "#FFE27A")
    }

    func testOpacitiesFollowTheVisualSpec() {
        XCTAssertEqual(KeepMarkTone.freshFillOpacityLight, 0.17, accuracy: 0.001)
        XCTAssertEqual(KeepMarkTone.freshFillOpacityDark, 0.22, accuracy: 0.001)
        XCTAssertEqual(
            KeepMarkTone.freshFillOpacityIncreasedContrast, 0.28,
            accuracy: 0.001)
        XCTAssertEqual(KeepMarkTone.freshStrokeOpacity, 0.30, accuracy: 0.001)
        XCTAssertEqual(KeepMarkTone.staleStrokeOpacity, 0.45, accuracy: 0.001)
        XCTAssertEqual(
            KeepMarkTone.increasedContrastStrokeOpacity, 0.35,
            accuracy: 0.001)
    }

    func testCountInkHoldsFourPointFiveToOne() {
        // The count ink is the legibility floor: it holds 4.5:1 against
        // the panel's thin material in both appearances, and the
        // Increase Contrast inks hold it with room to spare.
        XCTAssertGreaterThanOrEqual(contrast(KeepMarkTone.lightInkHex, "#FFFFFF"), 4.5)
        XCTAssertGreaterThanOrEqual(contrast(KeepMarkTone.darkInkHex, "#000000"), 4.5)
        XCTAssertGreaterThanOrEqual(
            contrast(KeepMarkTone.increasedContrastLightInkHex, "#FFFFFF"), 4.5)
        XCTAssertGreaterThanOrEqual(
            contrast(KeepMarkTone.increasedContrastDarkInkHex, "#000000"), 4.5)
    }

    func testCountInkHoldsAgainstThinMaterial() {
        XCTAssertGreaterThanOrEqual(contrast(KeepMarkTone.lightInkHex, "#F5F5F5"), 4.5)
        XCTAssertGreaterThanOrEqual(contrast(KeepMarkTone.darkInkHex, "#1E1E1E"), 4.5)
    }

    // MARK: - WCAG relative luminance

    private func contrast(_ a: String, _ b: String) -> Double {
        let l1 = luminance(a)
        let l2 = luminance(b)
        let hi = max(l1, l2)
        let lo = min(l1, l2)
        return (hi + 0.05) / (lo + 0.05)
    }

    private func luminance(_ hex: String) -> Double {
        var clean = hex
        if clean.hasPrefix("#") {
            clean.removeFirst()
        }
        XCTAssertEqual(clean.count, 6, "expected sRGB hex")
        let value = UInt64(clean, radix: 16) ?? 0
        let r = linearized(Double((value >> 16) & 0xFF) / 255)
        let g = linearized(Double((value >> 8) & 0xFF) / 255)
        let b = linearized(Double(value & 0xFF) / 255)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    private func linearized(_ channel: Double) -> Double {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
}
