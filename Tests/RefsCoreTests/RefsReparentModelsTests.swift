import Foundation
import XCTest

@testable import CaptureCore
@testable import RefsCore

/// The `bob ref reparent -f json` contract: real Bob reports decode,
/// presentation fields tolerate drift, identity fields gate authorization,
/// and Bob's reverse argv normalizes into a direct offline command.
final class RefsReparentModelsTests: XCTestCase {
    static func response(_ fixture: String) throws -> RefsReparentResponse {
        try JSONDecoder().decode(
            RefsReparentResponse.self, from: try RefsModelTests.fixtureData(fixture))
    }

    private func decode(_ json: String) throws -> RefsReparentResponse {
        try JSONDecoder().decode(RefsReparentResponse.self, from: Data(json.utf8))
    }

    // MARK: - Decode

    func testLiveTaskPreviewDecodes() throws {
        let response = try Self.response("refs-reparent-preview.json")
        XCTAssertEqual(response.schemaVersion, 1)
        XCTAssertEqual(response.command, "ref reparent")
        XCTAssertEqual(response.mode, "dry_run")
        XCTAssertEqual(response.ok, true)
        XCTAssertEqual(response.changed, true)
        XCTAssertEqual(response.applied, false)
        XCTAssertEqual(response.committed, false)
        XCTAssertEqual(response.sync?.ok, true)
        XCTAssertEqual(response.sync?.filesCommitted, 0)
        XCTAssertEqual(response.sync?.pushed, false)
        XCTAssertFalse(response.wroteFiles)
        let reference = try XCTUnwrap(response.reference)
        XCTAssertEqual(reference.path, "ref/papers/live_sase.md")
        XCTAssertEqual(reference.title, "Live Sase")
        XCTAssertEqual(reference.outcome, "moved")
        XCTAssertEqual(reference.ownership, "live_task")
        XCTAssertEqual(reference.from?.route, "sase")
        XCTAssertEqual(reference.from?.matched, "task_residence")
        XCTAssertEqual(reference.to?.route, "bob")
        XCTAssertEqual(reference.to?.kind, "project")
        XCTAssertEqual(reference.task?.blockID, "ref-live-sase")
        XCTAssertEqual(reference.task?.from, "sase.md")
        XCTAssertEqual(reference.task?.fromLine, 9)
        XCTAssertEqual(reference.note?.embedAfter, "bob#^ref-live-sase")
        XCTAssertEqual(reference.followUps.stayed, ["sase.md#^t-follow"])
        XCTAssertEqual(reference.followUps.moved, [])
        XCTAssertFalse(reference.relocated)
        XCTAssertFalse(reference.needsReconcile)
        XCTAssertEqual(reference.undo?.label, "move back")
        XCTAssertEqual(reference.undo?.argv.first, "bob")
        XCTAssertNil(reference.undoHint)
    }

    func testArchivedAndFrontmatterOnlyPreviewsDecode() throws {
        let archived = try XCTUnwrap(
            try Self.response("refs-reparent-archived-preview.json").reference)
        XCTAssertEqual(archived.ownership, "archived_task")
        XCTAssertEqual(archived.task?.from, "done/sase_done.md")
        XCTAssertEqual(archived.task?.to, "done/bob_done.md")

        let frontmatter = try XCTUnwrap(
            try Self.response("refs-reparent-frontmatter-preview.json").reference)
        XCTAssertEqual(frontmatter.outcome, "frontmatter_updated")
        XCTAssertEqual(frontmatter.ownership, "frontmatter_owned")
        XCTAssertNil(frontmatter.from)
        XCTAssertNil(frontmatter.task)
        XCTAssertEqual(frontmatter.marker, "follows_on_scan")
        XCTAssertNil(frontmatter.undo)
        XCTAssertEqual(
            frontmatter.undoHint, "there is no valid prior parent route for a reverse command")
    }

    func testAppliedRepairedAndUnchangedReportsDecode() throws {
        let applied = try Self.response("refs-reparent-applied.json")
        XCTAssertEqual(applied.mode, "offline")
        XCTAssertEqual(applied.applied, true)
        XCTAssertEqual(applied.committed, true)
        XCTAssertEqual(applied.commit?.subject, "bob ref reparent live_sase -> bob")
        XCTAssertEqual(applied.appliedPaths, ["bob.md", "ref/papers/live_sase.md", "sase.md"])
        XCTAssertNotNil(applied.recovery)
        XCTAssertTrue(applied.wroteFiles)

        let repaired = try Self.response("refs-reparent-repaired.json")
        XCTAssertEqual(repaired.reference?.outcome, "repaired")
        XCTAssertEqual(repaired.reference?.from?.route, repaired.reference?.to?.route)
        XCTAssertNil(repaired.reference?.undo)

        let unchanged = try Self.response("refs-reparent-unchanged.json")
        XCTAssertEqual(unchanged.reference?.outcome, "unchanged")
        XCTAssertEqual(unchanged.changed, false)
        XCTAssertFalse(unchanged.wroteFiles)
        XCTAssertNotNil(unchanged.reference?.undoHint)
    }

    func testRefusalDecodesWithItsTypedError() throws {
        let refusal = try Self.response("refs-reparent-refusal.json")
        XCTAssertEqual(refusal.ok, false)
        XCTAssertTrue(refusal.references.isEmpty)
        XCTAssertEqual(refusal.error?.code, "open_v1_tracker")
        XCTAssertEqual(refusal.error?.hint, "run bob ref migrate-tasks first")
        XCTAssertEqual(refusal.error?.candidates, [])
        XCTAssertEqual(RefsReparentProblemMapping.responseProblem(refusal), refusal.error)
    }

    func testPartialApplyKeepsAppliedAndCommittedFacts() throws {
        let partial = try Self.response("refs-reparent-partial.json")
        XCTAssertEqual(partial.ok, false)
        XCTAssertEqual(partial.applied, true)
        XCTAssertEqual(partial.committed, true)
        XCTAssertEqual(partial.deferredPaths, ["sase.md"])
        XCTAssertEqual(partial.error?.code, "partial_apply")
        XCTAssertTrue(partial.wroteFiles)
        XCTAssertNil(
            RefsReparentMoveBackCommand(response: partial, notePath: "ref/papers/live_sase.md"))
    }

    func testAbsentAndMistypedPresentationFieldsDecodeTolerantly() throws {
        let response = try decode(
            #"""
            {"schema_version":1,"ok":true,"command":"ref reparent","mode":"dry_run",
             "references":[{"path":"ref/a.md","outcome":"moved","to":{"route":"bob","future":1},
               "follow_ups":"later","relocated":"yes","task":{"block_id":7},
               "repaired_files":null,"brand_new_field":{"x":1}}],
             "sync":{"pre":"ok","post":"ok"},"warnings":"none","future_top":[1,2]}
            """#)
        let reference = try XCTUnwrap(response.reference)
        XCTAssertEqual(reference.followUps, RefsReparentFollowUps())
        XCTAssertFalse(reference.relocated)
        XCTAssertNil(reference.task?.blockID)
        XCTAssertEqual(reference.repairedFiles, [])
        XCTAssertEqual(response.warnings, [])
        // Rename's pre/post sync strings are not reparent's sync object.
        XCTAssertNil(response.sync?.ok)
        XCTAssertNil(response.applied)
        XCTAssertNil(
            RefsReparentAuthorization.validatePreview(response, notePath: "ref/a.md"))
    }

    func testMissingSchemaVersionFailsTheDecode() {
        XCTAssertThrowsError(try decode(#"{"ok":true,"command":"ref reparent"}"#))
    }

    func testMalformedErrorBodyStillMarksAFailure() throws {
        let response = try decode(
            #"{"schema_version":1,"ok":false,"command":"ref reparent","error":{"hint":7}}"#)
        XCTAssertEqual(response.error?.code, "unknown_error")
        XCTAssertNotNil(RefsReparentProblemMapping.responseProblem(response))
    }

    // MARK: - Authorization

    func testPreviewAuthorizesOnlyTheFrozenNote() throws {
        let preview = try Self.response("refs-reparent-preview.json")
        XCTAssertNil(
            RefsReparentAuthorization.validatePreview(preview, notePath: "ref/papers/live_sase.md"))
        XCTAssertEqual(
            RefsReparentAuthorization.validatePreview(preview, notePath: "ref/papers/other.md"),
            .wrongReference("ref/papers/live_sase.md"))
        // An apply report never authorizes as a preview, and vice versa.
        let applied = try Self.response("refs-reparent-applied.json")
        XCTAssertEqual(
            RefsReparentAuthorization.validatePreview(applied, notePath: "ref/papers/live_sase.md"),
            .wrongMode("offline"))
        XCTAssertEqual(
            RefsReparentAuthorization.validateApplied(preview, notePath: "ref/papers/live_sase.md"),
            .wrongMode("dry_run"))
        XCTAssertEqual(
            RefsReparentAuthorization.validatePreview(
                preview, notePath: "ref/papers/live_sase.md", route: "sase"),
            .wrongDestination(preview.reference?.to?.route))
        XCTAssertNil(
            RefsReparentAuthorization.validatePreview(
                preview, notePath: "ref/papers/live_sase.md",
                route: preview.reference?.to?.route))
    }

    func testIdentityFieldsAreRequired() throws {
        let base =
            #"{"schema_version":1,"ok":true,"command":"ref reparent","mode":"dry_run","references":[{"path":"ref/a.md","outcome":"moved","to":{"route":"bob"}}]}"#
        XCTAssertNil(
            RefsReparentAuthorization.validatePreview(try decode(base), notePath: "ref/a.md"))
        let cases: [(String, RefsReparentReportIssue)] = [
            (
                base.replacingOccurrences(of: "ref reparent", with: "ref rename"),
                .wrongCommand("ref rename")
            ),
            (
                base.replacingOccurrences(of: #""command":"ref reparent","#, with: ""),
                .wrongCommand(nil)
            ),
            (base.replacingOccurrences(of: #""ok":true"#, with: #""ok":false"#), .notOK),
            (
                base.replacingOccurrences(
                    of: #""outcome":"moved""#, with: #""outcome":"teleported""#),
                .missingOutcome
            ),
            (
                base.replacingOccurrences(
                    of: #""to":{"route":"bob"}"#, with: #""to":{"route":""}"#),
                .missingDestination
            ),
            (
                base.replacingOccurrences(of: #""path":"ref/a.md","#, with: ""),
                .wrongReference(nil)
            ),
            (
                base.replacingOccurrences(
                    of: #"[{"path":"ref/a.md","outcome":"moved","to":{"route":"bob"}}]"#, with: "[]"
                ),
                .referenceCount(0)
            ),
        ]
        for (json, issue) in cases {
            XCTAssertEqual(
                RefsReparentAuthorization.validatePreview(try decode(json), notePath: "ref/a.md"),
                issue, json)
        }
    }

    func testRefusalIsReportedAsRefused() throws {
        let refusal = try Self.response("refs-reparent-refusal.json")
        guard
            case .refused(let failure) = RefsReparentAuthorization.validatePreview(
                refusal, notePath: "ref/papers/v1_open.md")
        else {
            return XCTFail("expected a refusal")
        }
        XCTAssertEqual(failure.code, "open_v1_tracker")
    }

    // MARK: - Move back

    func testUndoNormalizesToADirectOfflineJSONCommand() throws {
        let applied = try Self.response("refs-reparent-applied.json")
        let command = try XCTUnwrap(
            RefsReparentMoveBackCommand(response: applied, notePath: "ref/papers/live_sase.md"))
        XCTAssertEqual(
            command.arguments,
            [
                "ref", "reparent", "-o", "-f", "json",
                "ref/papers/live_sase.md", "sase", "-b", "/vault", "-r", "/vault/ref",
            ])
        XCTAssertEqual(command.label, "move back")
    }

    func testRepairNoOpAndFrontmatterWithoutPriorParentOfferNoMoveBack() throws {
        for fixture in ["refs-reparent-repaired.json", "refs-reparent-unchanged.json"] {
            let response = try Self.response(fixture)
            XCTAssertNil(
                RefsReparentMoveBackCommand(
                    response: response, notePath: "ref/papers/live_sase.md"), fixture)
        }
        // Dry runs never offer move-back, even with an undo argv.
        XCTAssertNil(
            RefsReparentMoveBackCommand(
                response: try Self.response("refs-reparent-preview.json"),
                notePath: "ref/papers/live_sase.md"))
        // Another note's report never offers this note's move-back.
        XCTAssertNil(
            RefsReparentMoveBackCommand(
                response: try Self.response("refs-reparent-applied.json"),
                notePath: "ref/papers/other.md"))
    }

    func testUndoNormalizationKeepsFlagsAndRejectsMalformedArgv() {
        func normalize(_ argv: [String]) -> [String]? {
            RefsReparentMoveBackCommand(undo: RefsReparentUndo(argv: argv))?.arguments
        }
        // Bob's flags are kept; existing offline/json flags are not doubled.
        XCTAssertEqual(
            normalize(["bob", "ref", "reparent", "ref/a.md", "sase", "-F"]),
            ["ref", "reparent", "-o", "-f", "json", "ref/a.md", "sase", "-F"])
        XCTAssertEqual(
            normalize(["bob", "ref", "reparent", "-o", "--format", "json", "ref/a.md", "sase"]),
            ["ref", "reparent", "-o", "--format", "json", "ref/a.md", "sase"])
        XCTAssertEqual(
            normalize(["/opt/bin/bob", "ref", "reparent", "--format=json", "ref/a.md", "sase"]),
            ["ref", "reparent", "-o", "--format=json", "ref/a.md", "sase"])
        // A `--` separator keeps later tokens positional.
        XCTAssertEqual(
            normalize(["bob", "ref", "reparent", "--", "-d.md", "sase"]),
            ["ref", "reparent", "-o", "-f", "json", "--", "-d.md", "sase"])
        for argv in [
            [],
            ["bob"],
            ["bob", "ref", "reparent"],
            ["sh", "-c", "bob ref reparent a b"],
            ["bob", "ref", "rename", "ref/a.md", "b"],
            ["bobby", "ref", "reparent", "ref/a.md", "sase"],
            ["bob", "ref", "reparent", "ref/a.md", ""],
            ["bob", "ref", "reparent", "ref/a.md", "sa\0se"],
            ["bob", "ref", "reparent", "ref/a.md", "sase", "-d"],
            ["bob", "ref", "reparent", "ref/a.md", "sase", "--dry-run"],
            ["bob", "ref", "reparent", "ref/a.md", "sase", "-f", "human"],
            ["bob", "ref", "reparent", "ref/a.md", "sase", "-f"],
        ] {
            XCTAssertNil(normalize(argv), "\(argv)")
        }
        XCTAssertNil(RefsReparentMoveBackCommand(undo: nil))
    }

    // MARK: - Problems

    func testTransportProblemMapping() {
        XCTAssertEqual(
            RefsReparentProblemMapping.transportProblem(
                for: BobClientError.timedOut(command: ["bob"], seconds: 120)
            ).code, "timed_out")
        XCTAssertEqual(
            RefsReparentProblemMapping.transportProblem(
                for: BobClientError.processFailed(command: ["bob"], exitStatus: 2, stderr: "")
            ).code, "bob_too_old")
        XCTAssertEqual(
            RefsReparentProblemMapping.transportProblem(
                for: BobClientError.schemaMismatch(command: ["bob"], expected: 1, actual: 2)
            ).code, "unsupported_schema")
        XCTAssertEqual(
            RefsReparentProblemMapping.transportProblem(for: NSError(domain: "x", code: 1)).code,
            "transport")
    }

    // MARK: - Capability

    func testCatalogWithTheExactEntryIsSupported() throws {
        let catalog = String(
            decoding: try RefsModelTests.fixtureData("refs-catalog-reparent.json"), as: UTF8.self)
        XCTAssertEqual(RefsReparentCatalog.capability(exitStatus: 0, stdout: catalog), .supported)
    }

    func testOlderOrMalformedCatalogsAreUnsupported() throws {
        let missing = String(
            decoding: try RefsModelTests.fixtureData("refs-catalog-no-reparent.json"),
            as: UTF8.self)
        let unsupportedProtocol =
            #"{"schema_version":1,"ok":false,"code":"unsupported_protocol","min":2,"max":3,"message":"no"}"#
        let cases: [(Int32, String)] = [
            (0, missing),
            (2, unsupportedProtocol),
            (2, ""),
            (0, "not json"),
            (
                0,
                #"{"schema_version":2,"ok":true,"protocol":1,"entries":[{"id":"ref-reparent","path":["ref","reparent"]}]}"#
            ),
            (
                0,
                #"{"schema_version":1,"ok":true,"protocol":2,"entries":[{"id":"ref-reparent","path":["ref","reparent"]}]}"#
            ),
            (0, #"{"schema_version":1,"ok":true,"protocol":1}"#),
            (
                0,
                #"{"schema_version":1,"ok":true,"protocol":1,"entries":[{"id":"ref-reparent","path":["ref","move"]}]}"#
            ),
            (
                0,
                #"{"schema_version":1,"ok":true,"protocol":1,"entries":[{"id":"ref-reparent-v2","path":["ref","reparent"]}]}"#
            ),
        ]
        for (exit, stdout) in cases {
            XCTAssertEqual(
                RefsReparentCatalog.capability(exitStatus: exit, stdout: stdout), .unsupported,
                "exit \(exit): \(stdout.prefix(60))")
        }
    }

    func testTransientCatalogFailuresAreUnknown() {
        XCTAssertEqual(RefsReparentCatalog.capability(exitStatus: 1, stdout: ""), .unknown)
        XCTAssertEqual(RefsReparentCatalog.capability(exitStatus: 137, stdout: "{trunc"), .unknown)
        XCTAssertFalse(RefsReparentCapability.unknown.showsAction)
        XCTAssertFalse(RefsReparentCapability.unsupported.showsAction)
        XCTAssertTrue(RefsReparentCapability.supported.showsAction)
    }

    func testCapabilityCacheStoresDefinitiveVerdictsPerIdentity() async {
        let cache = RefsReparentCapabilityCache()
        let probes = ReparentProbeCounter()
        let first = await cache.resolve(
            identity: { "bob-A" },
            probe: {
                probes.increment()
                return .supported
            })
        let second = await cache.resolve(
            identity: { "bob-A" },
            probe: {
                probes.increment()
                return .unsupported
            })
        XCTAssertEqual(first, .supported)
        XCTAssertEqual(second, .supported)
        XCTAssertEqual(probes.value, 1)

        let replaced = await cache.resolve(
            identity: { "bob-B" },
            probe: {
                probes.increment()
                return .unsupported
            })
        XCTAssertEqual(replaced, .unsupported)
        XCTAssertEqual(cache.cached(identity: "bob-A"), .supported)
        XCTAssertEqual(cache.cached(identity: "bob-B"), .unsupported)

        cache.reset()
        XCTAssertNil(cache.cached(identity: "bob-A"))
    }

    func testCapabilityCacheNeverStoresTransientResults() async {
        let cache = RefsReparentCapabilityCache()
        let result = await cache.resolve(identity: { "bob-A" }, probe: { .unknown })
        XCTAssertEqual(result, .unknown)
        XCTAssertNil(cache.cached(identity: "bob-A"))
    }

    func testOldProbeCompletingAfterReplacementOrRecheckIsDropped() async {
        let cache = RefsReparentCapabilityCache()
        let identity = ReparentBox("bob-A")
        let replaced = await cache.resolve(
            identity: { identity.value },
            probe: {
                identity.value = "bob-B"
                return .supported
            })
        XCTAssertEqual(replaced, .unknown)
        XCTAssertNil(cache.cached(identity: "bob-A"))
        XCTAssertNil(cache.cached(identity: "bob-B"))

        let rechecked = await cache.resolve(
            identity: { "bob-A" },
            probe: {
                cache.reset()
                return .supported
            })
        XCTAssertEqual(rechecked, .unknown)
        XCTAssertNil(cache.cached(identity: "bob-A"))
    }

    // MARK: - Last used

    func testLastUsedRouteIsScopedPerVaultAndSeparateFromFileUnder() throws {
        let suite = "RefsReparentModelsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = RefsReparentLastUsedStore(defaults: defaults)
        XCTAssertNil(store.route(forVault: "/vault-a"))
        store.remember(route: "bob", forVault: "/vault-a")
        store.remember(route: "sase", forVault: "/vault-b")
        XCTAssertEqual(store.route(forVault: "/vault-a"), "bob")
        XCTAssertEqual(store.route(forVault: "/vault-b"), "sase")
        XCTAssertNil(defaults.string(forKey: "refFileUnderLastUsedParent"))
        store.forget(vault: "/vault-a")
        XCTAssertNil(store.route(forVault: "/vault-a"))
        XCTAssertEqual(store.route(forVault: "/vault-b"), "sase")
    }
}

final class ReparentProbeCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func increment() {
        lock.lock()
        defer { lock.unlock() }
        count += 1
    }
}

final class ReparentBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) {
        stored = value
    }

    var value: Value {
        get {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            stored = newValue
        }
    }
}
