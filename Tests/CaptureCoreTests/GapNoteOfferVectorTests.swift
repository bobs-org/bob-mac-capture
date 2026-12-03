import Foundation
import XCTest

@testable import CaptureCore

final class GapNoteOfferVectorTests: XCTestCase {
    func testBobOfferVectorsDecode() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/gap_notes/vectors.json")
        let data = try Data(contentsOf: url)
        let root = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any])
        let groups = try XCTUnwrap(root["groups"] as? [String: Any])
        let rows = try XCTUnwrap(groups["offer"] as? [[String: Any]])

        var decodedOffers = 0
        var beforeBeadsWithoutRunning = 0
        for row in rows {
            guard let expected = row["expected"] as? [String: Any] else {
                continue
            }
            let name = row["id"] as? String ?? "unnamed offer vector"
            let offerData = try JSONSerialization.data(
                withJSONObject: expected,
                options: [.sortedKeys]
            )
            let offer = try JSONDecoder().decode(CaptureGapNoteOffer.self, from: offerData)
            decodedOffers += 1

            XCTAssertEqual(offer.key, expected["key"] as? String, name)
            XCTAssertEqual(offer.pin, expected["pin"] as? String, name)
            XCTAssertEqual(offer.minutes, expected["minutes"] as? Int, name)
            XCTAssertEqual(offer.open, expected["open"] as? Bool, name)

            for (jsonKey, bead) in [("before", offer.before), ("after", offer.after)] {
                guard let expectedBead = expected[jsonKey] as? [String: Any] else {
                    XCTAssertNil(bead, "\(name): \(jsonKey)")
                    continue
                }
                XCTAssertNotNil(bead, "\(name): \(jsonKey)")
                XCTAssertEqual(
                    bead?.running,
                    expectedBead["running"] as? Bool ?? false,
                    "\(name): \(jsonKey).running"
                )
                if jsonKey == "before", expectedBead["running"] == nil {
                    beforeBeadsWithoutRunning += 1
                }
            }
        }

        let expectedOfferCount = rows.filter {
            $0["expected"] as? [String: Any] != nil
        }.count
        XCTAssertEqual(decodedOffers, expectedOfferCount)
        XCTAssertGreaterThan(beforeBeadsWithoutRunning, 0)
    }
}
