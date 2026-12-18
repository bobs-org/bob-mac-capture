import Foundation
import XCTest

@testable import CaptureCore

final class CaptureSnippetGoldenVectorsTests: XCTestCase {
    private struct GoldenVectors: Decodable {
        let schemaVersion: Int
        let expansion: [ExpansionVector]
        let catalog: [CatalogStub]
        let sessionTraces: [SessionTrace]

        enum CodingKeys: String, CodingKey {
            case schemaVersion = "schema_version"
            case expansion
            case catalog
            case sessionTraces = "session_traces"
        }
    }

    private struct CatalogStub: Decodable {}

    private struct ExpansionVector: Decodable {
        let name: String
        let template: String
        let encoding: SnipstopOffsetEncoding
        let text: String
        let stops: [SnipstopPlannedStop]
        let exit: Int
    }

    private struct SessionTrace: Decodable {
        let name: String
        let steps: [Step]
    }

    private struct Step: Decodable {
        let action: String
        let template: String?
        let encoding: SnipstopOffsetEncoding?
        let rangeStart: Int?
        let rangeEnd: Int?
        let editStart: Int?
        let editEnd: Int?
        let insertedLen: Int?
        let expect: Expect

        enum CodingKeys: String, CodingKey {
            case action
            case template
            case encoding
            case expect
            case rangeStart = "range_start"
            case rangeEnd = "range_end"
            case editStart = "edit_start"
            case editEnd = "edit_end"
            case insertedLen = "inserted_len"
        }
    }

    private struct Expect: Decodable {
        let cursor: Int?
        let active: Bool
        let index: Int
        let currentOffset: Int?
        let currentLength: Int?
        let stopCount: Int

        enum CodingKeys: String, CodingKey {
            case cursor
            case active
            case index
            case currentOffset = "current_offset"
            case currentLength = "current_length"
            case stopCount = "stop_count"
        }
    }

    private static let expectedDigest =
        "53274ffaad6297a3373d1986508f5316b9ee18eab893f40da930fc1d6d730d50"

    private func loadVectors() throws -> (Data, GoldenVectors) {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/golden_vectors.json")
        let data = try Data(contentsOf: url)
        let vectors = try JSONDecoder().decode(GoldenVectors.self, from: data)
        return (data, vectors)
    }

    func testGoldenVectorsDigestAndCounts() throws {
        let (data, vectors) = try loadVectors()
        XCTAssertEqual(PortableSHA256.hex(data), Self.expectedDigest)
        XCTAssertEqual(vectors.schemaVersion, 1)
        XCTAssertEqual(vectors.expansion.count, 13)
        XCTAssertEqual(vectors.sessionTraces.count, 3)
        XCTAssertEqual(vectors.catalog.count, 3)
    }

    func testEveryExpansionVectorMatchesThePlanner() throws {
        let (_, vectors) = try loadVectors()
        for vector in vectors.expansion {
            let actual = SnipstopExpansionPlanner.planRich(
                template: vector.template, encoding: vector.encoding)
            XCTAssertEqual(actual.text, vector.text, vector.name)
            XCTAssertEqual(actual.stops, vector.stops, vector.name)
            XCTAssertEqual(actual.exit, vector.exit, vector.name)
            XCTAssertEqual(actual.encoding, vector.encoding, vector.name)
        }
    }

    func testEverySessionTraceReplays() throws {
        let (_, vectors) = try loadVectors()
        XCTAssertEqual(
            vectors.sessionTraces.map(\.name),
            [
                "nested_push_sticky_edit_retreat_advance_utf16",
                "out_of_order_reaches_exit_utf16",
                "zwj_utf16_edit_exit_and_cancel",
            ]
        )
        for trace in vectors.sessionTraces {
            var session = CaptureSnippetSession.empty()
            for (stepIndex, step) in trace.steps.enumerated() {
                let context = "\(trace.name) step \(stepIndex) (\(step.action))"
                let cursor: Int?
                switch step.action {
                case "expand_rich":
                    let template = try XCTUnwrap(step.template, context)
                    let encoding = step.encoding ?? .utf16
                    let plan = SnipstopExpansionPlanner.planRich(
                        template: template, encoding: encoding)
                    let rangeStart = try XCTUnwrap(step.rangeStart, context)
                    let rangeEnd = try XCTUnwrap(step.rangeEnd, context)
                    session.expandRich(
                        rangeStart: rangeStart, rangeEnd: rangeEnd, stops: plan.stops)
                    cursor = session.currentStop?.offset
                case "advance":
                    cursor = session.advance()
                case "exit":
                    cursor = session.advance()
                    XCTAssertNil(cursor, "\(context): exit must not select a stop")
                case "retreat":
                    cursor = session.retreat()
                case "cancel":
                    session.clear()
                    cursor = nil
                case "apply_edit":
                    let editStart = try XCTUnwrap(step.editStart, context)
                    let editEnd = try XCTUnwrap(step.editEnd, context)
                    let insertedLen = try XCTUnwrap(step.insertedLen, context)
                    session.applyEdit(
                        editStart: editStart, editEnd: editEnd, insertedLen: insertedLen)
                    cursor = nil
                default:
                    XCTFail("\(context): unknown action")
                    return
                }
                XCTAssertEqual(cursor, step.expect.cursor, "\(context): cursor")
                XCTAssertEqual(session.isActive, step.expect.active, "\(context): active")
                XCTAssertEqual(
                    session.stops.count, step.expect.stopCount, "\(context): stop count")
                if step.expect.active {
                    XCTAssertEqual(session.index, step.expect.index, "\(context): index")
                    let current = try XCTUnwrap(session.currentStop, context)
                    XCTAssertEqual(
                        current.offset, try XCTUnwrap(step.expect.currentOffset),
                        "\(context): current offset")
                    XCTAssertEqual(
                        current.length, try XCTUnwrap(step.expect.currentLength),
                        "\(context): current length")
                } else {
                    XCTAssertEqual(session, .empty(), "\(context): final empty")
                    XCTAssertNil(step.expect.currentOffset, "\(context): current offset")
                    XCTAssertNil(step.expect.currentLength, "\(context): current length")
                }
            }
            XCTAssertEqual(session, .empty(), "\(trace.name): trace must end empty")
        }
    }

    func testDepthEightOverflowDropsOutermostSession() {
        var session = CaptureSnippetSession.empty()
        var lo = 0
        var hi = 1000
        let stop = [SnipstopPlannedStop(index: 1, location: 0, length: 1)]
        for _ in 0..<9 {
            session.expandRich(rangeStart: lo, rangeEnd: hi, stops: stop)
            lo += 1
            hi -= 1
        }
        XCTAssertTrue(session.isActive)
        XCTAssertEqual(session.sessions.count, CaptureSnippetSession.maxSessionDepth)
        XCTAssertEqual(session.stops.count, CaptureSnippetSession.maxSessionDepth)
        XCTAssertEqual(session.sessions.map(\.id), [1, 2, 3, 4, 5, 6, 7, 8])
        XCTAssertFalse(session.stops.contains(where: { $0.session == 0 }))
    }

    func testFieldIndicatorSuppressesExitOnlyStops() {
        let coalesced = SnipstopExpansionPlanner.planRich(
            template: "hello ${1:world}", encoding: .utf16)
        var session = CaptureSnippetSession.empty()
        session.expandRich(
            rangeStart: 0, rangeEnd: coalesced.text.utf16.count, stops: coalesced.stops)
        XCTAssertEqual(
            session.fieldIndicator,
            CaptureSnippetFieldIndicator(current: 1, total: 1))
        XCTAssertEqual(session.fieldIndicator?.accessibilityLabel, "Field 1 of 1")
        XCTAssertEqual(session.fieldIndicator?.footerCapsule, "⇥ 1/1")

        let distinct = SnipstopExpansionPlanner.planRich(
            template: "$1x$0y", encoding: .utf16)
        session = .empty()
        session.expandRich(
            rangeStart: 0, rangeEnd: distinct.text.utf16.count, stops: distinct.stops)
        XCTAssertEqual(
            session.fieldIndicator,
            CaptureSnippetFieldIndicator(current: 1, total: 1))
        XCTAssertEqual(session.advance(), 1)
        XCTAssertNil(session.fieldIndicator, "exit-only remaining stop is suppressed")
        XCTAssertEqual(session.currentStop?.stopIndex, 0)

        session = .empty()
        let exitOnly = SnipstopExpansionPlanner.planRich(template: "$0", encoding: .utf16)
        session.expandRich(rangeStart: 0, rangeEnd: 0, stops: exitOnly.stops)
        XCTAssertNil(session.fieldIndicator)
        XCTAssertEqual(session.currentStop?.stopIndex, 0)
    }

    func testAdvanceForEditorCompletesTrailingExit() {
        let plan = SnipstopExpansionPlanner.planRich(
            template: "$1x$0y", encoding: .utf16)
        var session = CaptureSnippetSession.empty()
        session.expandRich(
            rangeStart: 0, rangeEnd: plan.text.utf16.count, stops: plan.stops)
        XCTAssertEqual(session.advanceForEditor(), 1)
        XCTAssertFalse(session.isActive)

        let nestedOuter = SnipstopExpansionPlanner.planRich(
            template: "${1:outer}${2:end}", encoding: .utf16)
        let nestedInner = SnipstopExpansionPlanner.planRich(
            template: "x${1:in}$0", encoding: .utf16)
        session = .empty()
        session.expandRich(
            rangeStart: 0, rangeEnd: nestedOuter.text.utf16.count,
            stops: nestedOuter.stops)
        session.expandRich(
            rangeStart: 0, rangeEnd: 5, stops: nestedInner.stops)
        XCTAssertEqual(session.fieldIndicator?.current, 1)
        _ = session.advanceForEditor()
        XCTAssertEqual(session.currentStop?.stopIndex, 2)
        XCTAssertTrue(session.isActive)
    }

    func testReconcileFeedsApplyEditFromUTF16Diff() {
        let plan = SnipstopExpansionPlanner.planRich(
            template: "${1:hello}", encoding: .utf16)
        var session = CaptureSnippetSession.empty()
        session.expandRich(rangeStart: 0, rangeEnd: 5, stops: plan.stops)
        XCTAssertEqual(session.currentStop?.length, 5)
        session.reconcile(oldText: "hello", newText: "hellos")
        XCTAssertEqual(session.currentStop?.offset, 0)
        XCTAssertEqual(session.currentStop?.length, 6)
    }
}

private enum PortableSHA256 {
    static func hex(_ data: Data) -> String {
        hash(data).map { String(format: "%02x", $0) }.joined()
    }

    static func hash(_ data: Data) -> [UInt8] {
        var h0: UInt32 = 0x6a09_e667
        var h1: UInt32 = 0xbb67_ae85
        var h2: UInt32 = 0x3c6e_f372
        var h3: UInt32 = 0xa54f_f53a
        var h4: UInt32 = 0x510e_527f
        var h5: UInt32 = 0x9b05_688c
        var h6: UInt32 = 0x1f83_d9ab
        var h7: UInt32 = 0x5be0_cd19
        let k: [UInt32] = [
            0x428a_2f98, 0x7137_4491, 0xb5c0_fbcf, 0xe9b5_dba5, 0x3956_c25b, 0x59f1_11f1,
            0x923f_82a4, 0xab1c_5ed5, 0xd807_aa98, 0x1283_5b01, 0x2431_85be, 0x550c_7dc3,
            0x72be_5d74, 0x80de_b1fe, 0x9bdc_06a7, 0xc19b_f174, 0xe49b_69c1, 0xefbe_4786,
            0x0fc1_9dc6, 0x240c_a1cc, 0x2de9_2c6f, 0x4a74_84aa, 0x5cb0_a9dc, 0x76f9_88da,
            0x983e_5152, 0xa831_c66d, 0xb003_27c8, 0xbf59_7fc7, 0xc6e0_0bf3, 0xd5a7_9147,
            0x06ca_6351, 0x1429_2967, 0x27b7_0a85, 0x2e1b_2138, 0x4d2c_6dfc, 0x5338_0d13,
            0x650a_7354, 0x766a_0abb, 0x81c2_c92e, 0x9272_2c85, 0xa2bf_e8a1, 0xa81a_664b,
            0xc24b_8b70, 0xc76c_51a3, 0xd192_e819, 0xd699_0624, 0xf40e_3585, 0x106a_a070,
            0x19a4_c116, 0x1e37_6c08, 0x2748_774c, 0x34b0_bcb5, 0x391c_0cb3, 0x4ed8_aa4a,
            0x5b9c_ca4f, 0x682e_6ff3, 0x748f_82ee, 0x78a5_636f, 0x84c8_7814, 0x8cc7_0208,
            0x90be_fffa, 0xa450_6ceb, 0xbef9_a3f7, 0xc671_78f2,
        ]
        var message = [UInt8](data)
        let bitLength = UInt64(message.count) * 8
        message.append(0x80)
        while message.count % 64 != 56 {
            message.append(0)
        }
        var lengthBytes = [UInt8](repeating: 0, count: 8)
        var remaining = bitLength
        for i in stride(from: 7, through: 0, by: -1) {
            lengthBytes[i] = UInt8(remaining & 0xff)
            remaining >>= 8
        }
        message.append(contentsOf: lengthBytes)

        var offset = 0
        while offset < message.count {
            var w = [UInt32](repeating: 0, count: 64)
            for i in 0..<16 {
                let o = offset + i * 4
                w[i] =
                    (UInt32(message[o]) << 24) | (UInt32(message[o + 1]) << 16)
                    | (UInt32(message[o + 2]) << 8) | UInt32(message[o + 3])
            }
            for i in 16..<64 {
                let s0 =
                    rotateRight(w[i - 15], 7) ^ rotateRight(w[i - 15], 18)
                    ^ (w[i - 15] >> 3)
                let s1 =
                    rotateRight(w[i - 2], 17) ^ rotateRight(w[i - 2], 19)
                    ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var a = h0
            var b = h1
            var c = h2
            var d = h3
            var e = h4
            var f = h5
            var g = h6
            var hh = h7
            for i in 0..<64 {
                let s1 = rotateRight(e, 6) ^ rotateRight(e, 11) ^ rotateRight(e, 25)
                let ch = (e & f) ^ (~e & g)
                let temp1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
                let s0 = rotateRight(a, 2) ^ rotateRight(a, 13) ^ rotateRight(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let temp2 = s0 &+ maj
                hh = g
                g = f
                f = e
                e = d &+ temp1
                d = c
                c = b
                b = a
                a = temp1 &+ temp2
            }
            h0 = h0 &+ a
            h1 = h1 &+ b
            h2 = h2 &+ c
            h3 = h3 &+ d
            h4 = h4 &+ e
            h5 = h5 &+ f
            h6 = h6 &+ g
            h7 = h7 &+ hh
            offset += 64
        }
        return wordBytes(h0) + wordBytes(h1) + wordBytes(h2) + wordBytes(h3)
            + wordBytes(h4) + wordBytes(h5) + wordBytes(h6) + wordBytes(h7)
    }

    private static func rotateRight(_ value: UInt32, _ amount: UInt32) -> UInt32 {
        (value >> amount) | (value << (32 - amount))
    }

    private static func wordBytes(_ value: UInt32) -> [UInt8] {
        [
            UInt8((value >> 24) & 0xff),
            UInt8((value >> 16) & 0xff),
            UInt8((value >> 8) & 0xff),
            UInt8(value & 0xff),
        ]
    }
}
