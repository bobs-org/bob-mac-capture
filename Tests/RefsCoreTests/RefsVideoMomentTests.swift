import XCTest

@testable import RefsCore

/// Parser tests for the Copy card's `V` ("Video moment…") entry: plain
/// and clock-word timestamps, YouTube ID extraction, `?t=` offsets, and
/// the Markdown the card copies.
final class RefsVideoMomentTests: XCTestCase {
    private let videoURL = "https://www.youtube.com/watch?v=CikQoscoTsQ"
    private let otherURL = "https://www.youtube.com/watch?v=zASe_52Wtfw"

    func testParseTimestampAcceptsPlainAndSuffixedSeconds() {
        XCTAssertEqual(RefsVideoMoment.parseTimestamp("83"), 83)
        XCTAssertEqual(RefsVideoMoment.parseTimestamp("83s"), 83)
        XCTAssertEqual(RefsVideoMoment.parseTimestamp("  83s  "), 83)
    }

    func testParseTimestampAcceptsColonForms() {
        XCTAssertEqual(RefsVideoMoment.parseTimestamp("1:23"), 83)
        XCTAssertEqual(RefsVideoMoment.parseTimestamp("1:02:03"), 3_723)
        XCTAssertEqual(RefsVideoMoment.parseTimestamp("0:45"), 45)
    }

    func testParseTimestampAcceptsClockWords() {
        XCTAssertEqual(RefsVideoMoment.parseTimestamp("2m30s"), 150)
        XCTAssertEqual(RefsVideoMoment.parseTimestamp("1h2m3s"), 3_723)
        XCTAssertEqual(RefsVideoMoment.parseTimestamp("1h"), 3_600)
    }

    func testParseTimestampRejectsZeroMalformedAndBareSuffixMix() {
        XCTAssertNil(RefsVideoMoment.parseTimestamp(""))
        XCTAssertNil(RefsVideoMoment.parseTimestamp("0"))
        XCTAssertNil(RefsVideoMoment.parseTimestamp("0:00"))
        XCTAssertNil(RefsVideoMoment.parseTimestamp("1:99"))
        XCTAssertNil(RefsVideoMoment.parseTimestamp("1h30"))
        XCTAssertNil(RefsVideoMoment.parseTimestamp("abc"))
        XCTAssertNil(RefsVideoMoment.parseTimestamp("1:2:3:4"))
    }

    func testVideoIDExtractsAcrossYouTubeForms() {
        XCTAssertEqual(
            RefsVideoMoment.videoID(from: "https://www.youtube.com/watch?v=CikQoscoTsQ"),
            "CikQoscoTsQ"
        )
        XCTAssertEqual(
            RefsVideoMoment.videoID(from: "https://youtu.be/CikQoscoTsQ"),
            "CikQoscoTsQ"
        )
        XCTAssertEqual(
            RefsVideoMoment.videoID(from: "https://www.youtube.com/shorts/CikQoscoTsQ"),
            "CikQoscoTsQ"
        )
        XCTAssertEqual(
            RefsVideoMoment.videoID(from: "https://www.youtube.com/live/CikQoscoTsQ"),
            "CikQoscoTsQ"
        )
        XCTAssertEqual(
            RefsVideoMoment.videoID(from: "https://www.youtube-nocookie.com/embed/CikQoscoTsQ"),
            "CikQoscoTsQ"
        )
        XCTAssertNil(
            RefsVideoMoment.videoID(
                from: "https://www.youtube.com/results?search_query=x"))
        XCTAssertNil(
            RefsVideoMoment.videoID(
                from: "https://music.youtube.com/watch?v=CikQoscoTsQ"))
        XCTAssertNil(RefsVideoMoment.videoID(from: "https://example.com/watch?v=CikQoscoTsQ"))
        XCTAssertNil(RefsVideoMoment.videoID(from: "not a url"))
    }

    func testOffsetReadsTAndStartParameters() {
        XCTAssertEqual(
            RefsVideoMoment.offset(from: "https://www.youtube.com/watch?v=CikQoscoTsQ&t=83"),
            83
        )
        XCTAssertEqual(
            RefsVideoMoment.offset(from: "https://www.youtube.com/watch?v=CikQoscoTsQ&t=1m23s"),
            83
        )
        XCTAssertEqual(
            RefsVideoMoment.offset(from: "https://youtu.be/CikQoscoTsQ?t=83s"),
            83
        )
        XCTAssertNil(
            RefsVideoMoment.offset(from: "https://www.youtube.com/watch?v=CikQoscoTsQ")
        )
    }

    func testFormatLabelMatchesBobTimestampForms() {
        XCTAssertEqual(RefsVideoMoment.formatLabel(seconds: 45), "0:45")
        XCTAssertEqual(RefsVideoMoment.formatLabel(seconds: 83), "1:23")
        XCTAssertEqual(RefsVideoMoment.formatLabel(seconds: 3_723), "1:02:03")
    }

    func testParseTimestampDraftCopiesMomentLink() {
        guard case .success(.moment(let markdown)) = RefsVideoMoment.parse(
            draft: "1:23", itemURL: videoURL
        ) else {
            return XCTFail("expected a moment link for 1:23")
        }
        XCTAssertEqual(
            markdown,
            "[1:23](https://www.youtube.com/watch?v=CikQoscoTsQ&t=83s)"
        )
    }

    func testParseMatchingURLWithOffsetCopiesMomentLink() {
        guard case .success(.moment(let markdown)) = RefsVideoMoment.parse(
            draft: "https://youtu.be/CikQoscoTsQ?t=1m23s", itemURL: videoURL
        ) else {
            return XCTFail("expected a moment link for the timestamped share")
        }
        XCTAssertEqual(
            markdown,
            "[1:23](https://www.youtube.com/watch?v=CikQoscoTsQ&t=83s)"
        )
    }

    func testParseMatchingURLWithoutOffsetCopiesCanonicalURL() {
        guard case .success(.plainURL(let text)) = RefsVideoMoment.parse(
            draft: videoURL, itemURL: videoURL
        ) else {
            return XCTFail("expected the canonical URL for an untimestamped share")
        }
        XCTAssertEqual(text, videoURL)
    }

    func testParseRejectsOtherVideosGarbageAndEmpty() {
        guard case .failure(.differentVideo) = RefsVideoMoment.parse(
            draft: otherURL, itemURL: videoURL
        ) else {
            return XCTFail("expected a different-video rejection")
        }
        guard case .failure(.badTimestamp) = RefsVideoMoment.parse(
            draft: "soon", itemURL: videoURL
        ) else {
            return XCTFail("expected a bad-timestamp rejection")
        }
        guard case .failure(.empty) = RefsVideoMoment.parse(draft: "  ", itemURL: videoURL) else {
            return XCTFail("expected an empty rejection")
        }
        guard case .failure(.badTimestamp) = RefsVideoMoment.parse(
            draft: "https://www.youtube.com/watch?v=CikQoscoTsQ&t=soon", itemURL: videoURL
        ) else {
            return XCTFail("expected a bad-offset rejection")
        }
    }
}
