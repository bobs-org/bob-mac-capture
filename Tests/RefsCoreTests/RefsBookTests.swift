import Foundation
import XCTest

@testable import RefsCore

/// Book rollup decoding, model propagation, and queue captions for the
/// `mac_rows` phase: one row per book, `read/total` kickers, and
/// older-CLI payloads that lack `book`.
final class RefsBookTests: XCTestCase {
    func bookRecord(
        path: String = "ref/books/small_book.md",
        total: Int = 17,
        read: Int = 4,
        skipped: Int = 0,
        currentTitle: String? = "The Fifth Chapter"
    ) -> RefRecord {
        let current =
            currentTitle.map {
                RefBookCurrent(
                    blockID: "ch-5",
                    title: $0,
                    link: "[[book_small.md#^ch-5]]",
                    statusSymbol: " ",
                    statusName: "Next"
                )
            }
        return RefRecord(
            path: path,
            link: "[[\(path)]]",
            title: "Small Book",
            refType: "books",
            sourcePDF: "lib/books/small_book.pdf",
            book: RefBookSummary(
                project: "book_small.md",
                total: total,
                read: read,
                skipped: skipped,
                current: current
            )
        )
    }

    func bookItem(
        total: Int = 17,
        read: Int = 4,
        skipped: Int = 0,
        currentTitle: String? = "The Fifth Chapter"
    ) -> RefItem {
        RefItem(
            id: "ref/books/small_book.md",
            link: "[[ref/books/small_book.md]]",
            rawTitle: "Small Book",
            stem: "small_book",
            kind: .book,
            state: .reading,
            isBlocked: false,
            pdfPath: "lib/books/small_book.pdf",
            book: RefBookSummary(
                project: "book_small.md",
                total: total,
                read: read,
                skipped: skipped,
                current: currentTitle.map {
                    RefBookCurrent(
                        blockID: "ch-5",
                        title: $0,
                        link: "[[book_small.md#^ch-5]]"
                    )
                }
            )
        )
    }

    func testBookDecodesFromListJSON() throws {
        let record = try JSONDecoder().decode(
            RefRecord.self,
            from: Data(
                """
                {"path":"ref/books/b.md","link":"[[ref/books/b]]","title":"B",
                 "ref_type":"books","source_pdf":"lib/books/b.pdf",
                 "book":{"project":"book_b.md","chapters":{
                   "total":17,"read":4,"skipped":1,
                   "current":{"block_id":"ch-5","title":"Five",
                     "link":"[[book_b.md#^ch-5]]",
                     "status_symbol":" ","status_name":"Next"},
                   "rows":[]}}}
                """.utf8
            )
        )
        XCTAssertEqual(record.book?.project, "book_b.md")
        XCTAssertEqual(record.book?.total, 17)
        XCTAssertEqual(record.book?.read, 4)
        XCTAssertEqual(record.book?.skipped, 1)
        XCTAssertEqual(record.book?.current?.title, "Five")
    }

    func testOlderCliWithoutBookDecodesAsNil() throws {
        let record = try JSONDecoder().decode(
            RefRecord.self,
            from: Data(
                """
                {"path":"ref/chat/x.md","link":"[[ref/chat/x]]","title":"X"}
                """.utf8
            )
        )
        XCTAssertNil(record.book)
    }

    func testInvalidBookPayloadPreservesRow() throws {
        let record = try JSONDecoder().decode(
            RefRecord.self,
            from: Data(
                """
                {"path":"ref/books/b.md","link":"[[ref/books/b]]","title":"B",
                 "source_pdf":"lib/books/b.pdf",
                 "book":{"project":"","chapters":{
                   "total":-1,"read":-2,"skipped":-3}}}
                """.utf8
            )
        )
        XCTAssertEqual(record.path, "ref/books/b.md")
        XCTAssertNil(record.book)
    }

    func testDetailRowsAreIgnoredInQueueDecoding() throws {
        let record = try JSONDecoder().decode(
            RefRecord.self,
            from: Data(
                """
                {"path":"ref/books/b.md","link":"[[ref/books/b]]","title":"B",
                 "source_pdf":"lib/books/b.pdf",
                 "book":{"project":"book_b.md","chapters":{
                   "total":2,"read":1,"skipped":0,
                   "rows":[{"block_id":"a","title":"A",
                     "link":"[[book_b.md#^a]]",
                     "status_symbol":"x","status_name":"Read"}]}}}
                """.utf8
            )
        )
        XCTAssertEqual(record.book?.total, 2)
        XCTAssertEqual(record.book?.read, 1)
    }

    func testCacheRoundTripPreservesBook() throws {
        let response = try JSONDecoder().decode(
            RefsListResponse.self,
            from: Data(
                """
                {"schema_version":1,"refs":[
                 {"path":"ref/books/b.md","link":"[[ref/books/b]]","title":"B",
                  "source_pdf":"lib/books/b.pdf",
                  "book":{"project":"book_b.md","chapters":{
                    "total":17,"read":4,"skipped":0,
                    "current":{"block_id":"ch-5","title":"Five",
                      "link":"[[book_b.md#^ch-5]]"}}}}]}
                """.utf8
            )
        )
        let snapshot = RefsSnapshot(
            fetchedAt: Date(timeIntervalSince1970: 1_760_000_000),
            records: response.refs
        )
        let data = try RefsStoreCodecs.encoder().encode(snapshot)
        let roundTripped = try RefsStoreCodecs.decoder().decode(
            RefsSnapshot.self,
            from: data
        )
        XCTAssertEqual(roundTripped, snapshot)
        XCTAssertEqual(roundTripped.records.first?.book?.read, 4)
    }

    func testModelPropagationKeepsBook() {
        let record = bookRecord()
        let item = RefItem.make(from: record, gitAddedDates: [:])
        XCTAssertEqual(item?.book?.total, 17)
        XCTAssertEqual(item?.book?.current?.title, "The Fifth Chapter")

        let snapshot = RefsSnapshot(
            fetchedAt: Date(timeIntervalSince1970: 1),
            records: [record]
        )
        let items = RefsCatalog.items(from: snapshot)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.book?.read, 4)
    }

    func testOneReferenceYieldsOneQueueItem() {
        let snapshot = RefsSnapshot(
            fetchedAt: Date(timeIntervalSince1970: 1),
            records: [bookRecord()]
        )
        XCTAssertEqual(RefsCatalog.items(from: snapshot).count, 1)
    }

    func testCaptionShowsProgressAndNext() {
        let signals = RefsSignals()
        XCTAssertEqual(
            RefsCaption.caption(for: bookItem(), in: .reading, signals: signals),
            "Book · 4/17 · next The Fifth Chapter"
        )
    }

    func testCaptionOmitsNextWhenCurrentIsNull() {
        let signals = RefsSignals()
        XCTAssertEqual(
            RefsCaption.caption(
                for: bookItem(currentTitle: nil), in: .reading, signals: signals
            ),
            "Book · 4/17"
        )
    }

    func testCaptionShowsSkippedSeparately() {
        let signals = RefsSignals()
        XCTAssertEqual(
            RefsCaption.caption(
                for: bookItem(read: 4, skipped: 2), in: .reading, signals: signals
            ),
            "Book · 4/17 · next The Fifth Chapter · skipped 2"
        )
    }

    func testCaptionOmitsZeroChapterBooks() {
        let signals = RefsSignals()
        XCTAssertEqual(
            RefsCaption.caption(
                for: bookItem(total: 0, read: 0, currentTitle: nil),
                in: .reading,
                signals: signals
            ),
            "Book"
        )
    }

    func testCaptionKeepsAllReadFraction() {
        let signals = RefsSignals()
        XCTAssertEqual(
            RefsCaption.caption(
                for: bookItem(total: 17, read: 17, currentTitle: nil),
                in: .reading,
                signals: signals
            ),
            "Book · 17/17"
        )
    }

    func testLegacyRowKeepsExistingCaption() {
        let signals = RefsSignals()
        let plain = RefItem(
            id: "ref/chat/x.md",
            link: "[[ref/chat/x]]",
            rawTitle: "X",
            stem: "x",
            kind: .chat,
            state: .ready,
            isBlocked: false,
            pdfPath: "lib/chat/x.pdf"
        )
        XCTAssertEqual(
            RefsCaption.caption(for: plain, in: .ready, signals: signals),
            "Chat"
        )
    }

    func testSearchHighlightOffsetsSurviveKicker() {
        let item = RefItem(
            id: "s",
            link: "[[s]]",
            rawTitle: "Weekly links roundup",
            stem: "omnigent_notes",
            kind: .book,
            state: .reading,
            isBlocked: false,
            pdfPath: "lib/omnigent_notes.pdf",
            book: RefBookSummary(
                project: "book_s.md",
                total: 17,
                read: 4,
                skipped: 0,
                current: RefBookCurrent(
                    blockID: "ch-5",
                    title: "Five",
                    link: "[[book_s.md#^ch-5]]"
                )
            )
        )
        let signals = RefsSignals()
        let listing = RefsRanker.listing([item], query: "omnigent", scope: .all, signals: signals)
        let match = listing.matches["s"]
        let (text, range) = RefsCaption.captionWithMatch(
            for: item, in: nil, signals: signals, match: match
        )
        XCTAssertTrue(text.hasPrefix("Book · 4/17 · next Five"))
        XCTAssertTrue(text.hasSuffix("omnigent_notes"))
        guard let found = range else {
            return XCTFail("book caption carries no match range")
        }
        let hit = text[
            text.index(text.startIndex, offsetBy: found.lowerBound)
                ..< text.index(text.startIndex, offsetBy: found.upperBound)]
        XCTAssertEqual(String(hit), "omnigent")
    }
}
