import XCTest

@testable import CaptureCore

/// The color of a machine's count, against colors printed by SASE's own code.
final class MachineCapacityInkTests: XCTestCase {
    private struct Load: Decodable {
        let tone: String
        let used: Double?
        let limit: Double
        /// Text, then background.
        let dark: [String]
        let light: [String]
    }

    private func ink(
        _ used: Double?, of limit: Double?, tone: MachineCapacityFace.Tone = .room
    ) -> MachineCapacityInk {
        MachineCapacityInk(tone: tone, used: used, limit: limit)
    }

    func testEveryLoadHasTheColorsSaseGivesIt() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/capacity/sase-colors.json")
        let loads = try JSONDecoder().decode([Load].self, from: Data(contentsOf: url))
        XCTAssertGreaterThan(loads.count, 300)
        var seen: Set<String> = []
        for load in loads {
            let tone = try XCTUnwrap(MachineCapacityFace.Tone(rawValue: load.tone))
            let ink = ink(load.used, of: load.limit, tone: tone)
            let name = "\(load.tone) \(load.used.map { "\($0)" } ?? "?")/\(load.limit)"
            for (dark, expected) in [(true, load.dark), (false, load.light)] {
                let colors = ink.colors(dark: dark)
                XCTAssertEqual([colors.text, colors.background], expected, name)
            }
            seen.insert("\(ink)")
        }
        XCTAssertEqual(seen.count, 12, "ten steps, exhausted, and neutral: \(seen.sorted())")
    }

    func testFullMeansFullAtTwoDecimals() {
        XCTAssertEqual(ink(31.9, of: 32), .step(0))
        XCTAssertEqual(ink(31.996, of: 32), .exhausted)
        XCTAssertEqual(ink(32, of: 32), .exhausted)
        XCTAssertEqual(ink(33.5, of: 32), .exhausted)
        // Stored slightly below 11.995, so it rounds to 11.99.
        XCTAssertEqual(ink(11.995, of: 12), .step(0))
    }

    func testTheScreenshotsLoads() {
        XCTAssertEqual(ink(20, of: 32), .step(3))
        XCTAssertEqual(ink(0, of: 20), .step(9))
        XCTAssertEqual(ink(0, of: 4), .step(9))
        // Bob's rounded `fill` would be one step off for these two.
        XCTAssertEqual(ink(19, of: 32), .step(3))
        XCTAssertEqual(ink(3, of: 32), .step(8))
    }

    func testOnlyAKnownLoadGetsAStep() {
        XCTAssertEqual(ink(1, of: 8, tone: .blocked), .exhausted)
        XCTAssertEqual(ink(nil, of: nil, tone: .blocked), .exhausted)
        XCTAssertEqual(ink(1, of: 8, tone: .unknown), .neutral)
        for (used, limit) in [
            (nil, 8), (1, nil), (nil, nil), (0, 0), (1, -8), (.nan, 8), (1, .nan),
            (.infinity, 8), (1, .infinity),
        ] as [(Double?, Double?)] {
            XCTAssertEqual(ink(used, of: limit), .neutral, "\(used as Any)/\(limit as Any)")
        }
        XCTAssertEqual(ink(-1, of: 8), .step(9))
        XCTAssertEqual(ink(4.25, of: 5, tone: .noRoom), .step(1), "a partly free 0")
        XCTAssertEqual(ink(5, of: 5, tone: .noRoom), .exhausted, "a full 0")
    }

    func testEveryCountReadsOnItsBadge() {
        let inks = MachineCapacityInk.steps.map(MachineCapacityInk.step) + [.exhausted, .neutral]
        for ink in inks {
            for dark in [true, false] {
                let colors = ink.colors(dark: dark)
                XCTAssertGreaterThanOrEqual(
                    contrast(colors.text, colors.background), 4.5, "\(ink), dark: \(dark)")
            }
        }
    }

    private func contrast(_ one: String, _ other: String) -> Double {
        func luminance(_ hex: String) -> Double {
            let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
            let channels = [16, 8, 0].map { shift -> Double in
                let channel = Double((value >> UInt32(shift)) & 0xff) / 255
                return channel <= 0.03928
                    ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
        }
        let pair = [luminance(one), luminance(other)].sorted()
        return (pair[1] + 0.05) / (pair[0] + 0.05)
    }
}
