import Foundation
import XCTest

@testable import CaptureCore

final class SnipstopModelsValidationTests: XCTestCase {
    private func entry(
        trigger: String = "demo",
        canonical: String = "demo",
        match: SnipstopMatchMode = .word,
        text: String = "hello",
        stops: [SnipstopPlannedStop] = [],
        exit: Int = 5,
        directTab: Bool = true
    ) -> SnipstopExportEntry {
        SnipstopExportEntry(
            trigger: trigger,
            canonical: canonical,
            match: match,
            text: text,
            stopsUTF16: stops,
            exitUTF16: exit,
            directTab: directTab,
            description: nil
        )
    }

    private func document(
        entries: [SnipstopExportEntry],
        schemaVersion: Int = 1,
        profile: String = "capture",
        tabMode: SnipstopCaptureTabMode = .all
    ) -> SnipstopExportDocument {
        SnipstopExportDocument(
            schemaVersion: schemaVersion,
            profile: profile,
            revision: "sha256:demo",
            tabMode: tabMode,
            entries: entries
        )
    }

    func testValidDocumentDecodesAndIndexes() throws {
        let json = """
            {"schema_version":1,"profile":"capture","revision":"sha256:demo",\
            "tab_mode":"allowlist","entries":[\
            {"trigger":"demo","canonical":"demo","match":"word","text":"hello",\
            "stops_utf16":[],"exit_utf16":5,"direct_tab":true,"description":null},\
            {"trigger":"--","canonical":"--","match":"suffix","text":"—",\
            "stops_utf16":[],"exit_utf16":1,"direct_tab":true,"description":null}]}
            """
        let decoded = try JSONDecoder().decode(
            SnipstopExportDocument.self, from: Data(json.utf8))
        let snapshot = try decoded.validatedSnapshot()
        XCTAssertEqual(snapshot.tabMode, .allowlist)
        XCTAssertEqual(snapshot.revision, "sha256:demo")
        XCTAssertEqual(snapshot.source, .snipstop)
        XCTAssertEqual(snapshot.wordEntriesByTrigger["demo"]?.text, "hello")
        XCTAssertEqual(snapshot.suffixEntries.map(\.trigger), ["--"])
        XCTAssertEqual(snapshot.maxTriggerUTF16Length, 4)
    }

    func testSuffixEntriesSortLongestTriggerFirst() throws {
        let snapshot = try document(entries: [
            entry(trigger: "--", canonical: "--", match: .suffix, text: "—", exit: 1),
            entry(
                trigger: "a__b", canonical: "a__b", match: .suffix,
                text: "a__b", exit: 4),
        ]).validatedSnapshot()
        XCTAssertEqual(snapshot.suffixEntries.map(\.trigger), ["a__b", "--"])
        XCTAssertTrue(snapshot.wordEntriesByTrigger.isEmpty)
    }

    func testRejectsBadSchemaVersion() {
        XCTAssertThrowsError(
            try document(entries: [], schemaVersion: 2).validatedSnapshot()
        ) { error in
            XCTAssertEqual(error as? SnipstopCatalogError, .invalidSchemaVersion(actual: 2))
        }
    }

    func testRejectsBadProfile() {
        XCTAssertThrowsError(
            try document(entries: [], profile: "global").validatedSnapshot()
        ) { error in
            XCTAssertEqual(
                error as? SnipstopCatalogError,
                .invalidProfile(expected: "capture", actual: "global"))
        }
    }

    func testSaseScopeRequiresSaseProfile() throws {
        let snapshot = try document(entries: [], profile: "sase")
            .validatedSnapshot(expectedProfile: "sase")
        XCTAssertTrue(snapshot.entries.isEmpty)
        XCTAssertThrowsError(
            try document(entries: [], profile: "capture")
                .validatedSnapshot(expectedProfile: "sase")
        ) { error in
            XCTAssertEqual(
                error as? SnipstopCatalogError,
                .invalidProfile(expected: "sase", actual: "capture"))
        }
    }

    func testRejectsEmptyAndDuplicateTriggers() {
        XCTAssertThrowsError(
            try document(entries: [entry(trigger: "")]).validatedSnapshot()
        ) { error in
            XCTAssertEqual(error as? SnipstopCatalogError, .emptyTrigger)
        }
        XCTAssertThrowsError(
            try document(entries: [entry(), entry()]).validatedSnapshot()
        ) { error in
            XCTAssertEqual(
                error as? SnipstopCatalogError, .duplicateTrigger("demo"))
        }
    }

    func testRejectsNegativeAndOutOfBoundsStops() {
        let negative = entry(
            text: "hello",
            stops: [SnipstopPlannedStop(index: 1, location: 0, length: -1)],
            exit: 5)
        XCTAssertThrowsError(try document(entries: [negative]).validatedSnapshot()) {
            error in
            XCTAssertEqual(
                error as? SnipstopCatalogError,
                .negativeStopRange(trigger: "demo", index: 1, location: 0, length: -1))
        }
        let pastEnd = entry(
            text: "hello",
            stops: [SnipstopPlannedStop(index: 1, location: 4, length: 2)],
            exit: 5)
        XCTAssertThrowsError(try document(entries: [pastEnd]).validatedSnapshot()) {
            error in
            XCTAssertEqual(
                error as? SnipstopCatalogError,
                .stopOutOfBounds(trigger: "demo", location: 4, length: 2, textUTF16Length: 5))
        }
        let badExit = entry(exit: 6)
        XCTAssertThrowsError(try document(entries: [badExit]).validatedSnapshot()) {
            error in
            XCTAssertEqual(
                error as? SnipstopCatalogError,
                .exitOutOfBounds(trigger: "demo", exit: 6, textUTF16Length: 5))
        }
    }

    func testRejectsSurrogateSplits() {
        // U+1F9ED is two UTF-16 code units; offset 1 splits the pair.
        let splitStop = entry(
            text: "🧭x",
            stops: [SnipstopPlannedStop(index: 1, location: 1, length: 0)],
            exit: 3)
        XCTAssertThrowsError(
            try document(entries: [splitStop]).validatedSnapshot()
        ) { error in
            XCTAssertEqual(
                error as? SnipstopCatalogError, .surrogateSplit(trigger: "demo", offset: 1))
        }
        let splitExit = entry(text: "🧭x", exit: 1)
        XCTAssertThrowsError(
            try document(entries: [splitExit]).validatedSnapshot()
        ) { error in
            XCTAssertEqual(
                error as? SnipstopCatalogError, .surrogateSplit(trigger: "demo", offset: 1))
        }
    }

    func testRejectsMalformedStopOrdering() {
        let descending = entry(
            text: "hello world",
            stops: [
                SnipstopPlannedStop(index: 2, location: 0, length: 0),
                SnipstopPlannedStop(index: 1, location: 6, length: 0),
            ],
            exit: 11)
        XCTAssertThrowsError(
            try document(entries: [descending]).validatedSnapshot()
        ) { error in
            guard case .invalidStopOrdering(let trigger, _) = error as? SnipstopCatalogError
            else {
                return XCTFail("Expected invalidStopOrdering, got \(error)")
            }
            XCTAssertEqual(trigger, "demo")
        }
        let zeroFirst = entry(
            text: "hello",
            stops: [
                SnipstopPlannedStop(index: 0, location: 0, length: 0),
                SnipstopPlannedStop(index: 1, location: 5, length: 0),
            ],
            exit: 5)
        XCTAssertThrowsError(
            try document(entries: [zeroFirst]).validatedSnapshot()
        ) { error in
            guard case .invalidStopOrdering = error as? SnipstopCatalogError else {
                return XCTFail("Expected invalidStopOrdering, got \(error)")
            }
        }
        let trailingZero = entry(
            text: "hello",
            stops: [
                SnipstopPlannedStop(index: 1, location: 0, length: 0),
                SnipstopPlannedStop(index: 0, location: 5, length: 0),
            ],
            exit: 5)
        XCTAssertNoThrow(try document(entries: [trailingZero]).validatedSnapshot())
    }

    func testFallbackSnapshot() {
        let snapshot = SnipstopCatalogSnapshot.fallback
        XCTAssertEqual(snapshot.source, .fallback)
        XCTAssertEqual(snapshot.tabMode, .all)
        XCTAssertEqual(snapshot.entries.count, 1)
        let entry = try? XCTUnwrap(snapshot.entries.first)
        XCTAssertEqual(entry?.trigger, "--")
        XCTAssertEqual(entry?.match, .suffix)
        XCTAssertEqual(entry?.text, "—")
        XCTAssertEqual(entry?.exitUTF16, 1)
        XCTAssertEqual(entry?.directTab, true)
        XCTAssertEqual(snapshot.suffixEntries.count, 1)
        XCTAssertEqual(snapshot.maxTriggerUTF16Length, 2)
    }
}
