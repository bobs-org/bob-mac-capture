import CaptureCore
import Foundation

/// The `bob` calls the Refs library refreshes from. Lanes match the
/// refresh table: `refs-list` for the snapshot, `refs-git` for the added-
/// date backfill, `refs-plan` for Today, `refs-show` for the inspector's
/// per-note hydration, `refs-code` for the Copy card catalog, `refs-links`
/// for recorded URI links, `refs-rename`
/// for the non-cancelling rename, `refs-reparent-preview` and the
/// non-cancelling `refs-reparent` for Change Parent (with
/// `refs-reparent-capability` for its catalog probe), and `refs-pull` for
/// the vault fast-forward before a panel show or refresh.
public protocol RefsFetching: Sendable {
    func list(gitDates: Bool) async throws -> RefsListResponse
    func plan() async throws -> RefsPlanResponse
    func show(path: String) async throws -> RefsShowResponse
    func code(path: String) async throws -> RefsCodeResponse
    func links(path: String) async throws -> RefsLinksResponse
    func scan() async throws -> RefsScanResponse
    func rename(notePath: String, name: String) async throws -> RefsRenameResponse
    func linkToToday(
        notePath: String, selector: RefsTodayLinkSelector, dryRun: Bool
    ) async throws -> RefsTodayLinkResponse
    /// Whether this Bob lists the exact `ref-reparent` catalog entry.
    /// `recheck` forgets every remembered verdict first.
    func reparentCapability(recheck: Bool) async -> RefsReparentCapability
    /// `bob ref reparent` for one reference: a dry run on the cancelling
    /// `refs-reparent-preview` lane, or an offline apply on the
    /// non-cancelling `refs-reparent` lane.
    func reparent(
        notePath: String, route: String, dryRun: Bool
    ) async throws -> RefsReparentResponse
    /// Runs Bob's own reverse command on the `refs-reparent` lane.
    func moveBack(_ command: RefsReparentMoveBackCommand) async throws -> RefsReparentResponse
    func pull() async throws
}

public enum RefsFetchingError: Error, Sendable {
    case unsupported
}

public extension RefsFetching {
    /// Older fake fetchers need not implement `ref code` unless a Copy-card
    /// test exercises it. The production fetcher maps clap's unknown-
    /// subcommand failure to `.unsupported`.
    func code(path: String) async throws -> RefsCodeResponse {
        throw RefsFetchingError.unsupported
    }

    /// Older fake fetchers need not implement `ref links` unless a Copy-card
    /// test exercises it. The production fetcher maps clap's unknown-
    /// subcommand failure to `.unsupported`.
    func links(path: String) async throws -> RefsLinksResponse {
        throw RefsFetchingError.unsupported
    }

    /// Older fake fetchers need not implement the Today-link lane unless a
    /// panel-model test exercises it. The production fetcher supplies the
    /// Bob-backed implementation below.
    func linkToToday(
        notePath: String, selector: RefsTodayLinkSelector, dryRun: Bool
    ) async throws -> RefsTodayLinkResponse {
        throw RefsFetchingError.unsupported
    }

    /// Older fake fetchers need not implement the pull lane unless a
    /// pull test exercises it. The production fetcher runs
    /// `bob vault-sync -q` on the `refs-pull` lane.
    func pull() async throws {
        throw RefsFetchingError.unsupported
    }

    /// Fake fetchers that predate Change Parent report no support, so the
    /// action stays hidden unless a test opts in.
    func reparentCapability(recheck: Bool) async -> RefsReparentCapability {
        .unsupported
    }

    func reparent(
        notePath: String, route: String, dryRun: Bool
    ) async throws -> RefsReparentResponse {
        throw RefsFetchingError.unsupported
    }

    func moveBack(_ command: RefsReparentMoveBackCommand) async throws -> RefsReparentResponse {
        throw RefsFetchingError.unsupported
    }
}

public final class BobRefsFetcher: RefsFetching, @unchecked Sendable {
    /// A scan takes seconds: the hook can wait out SSH timeouts and a
    /// 347-PDF scan takes about 8 s, so the scan lane allows 5 minutes.
    public static let scanTimeout: TimeInterval = 300

    /// A rename may wait for bob's sync and scan locks, then run both sync
    /// cycles. Keep the client timeout above those server-side budgets.
    public static let renameTimeout: TimeInterval = 180

    public static let todayLinkTimeout: TimeInterval = 30

    private let client: BobProcessClient
    private let reparentCapabilityCache = RefsReparentCapabilityCache()

    public init(client: BobProcessClient) {
        self.client = client
    }

    public func list(gitDates: Bool) async throws -> RefsListResponse {
        var arguments = ["ref", "list", "-R", "all", "-A", "-f", "json"]
        if gitDates {
            arguments.append("-g")
        }
        return try await client.decode(
            arguments: arguments,
            expectedSchema: 1,
            lane: gitDates ? "refs-git" : "refs-list"
        )
    }

    public func plan() async throws -> RefsPlanResponse {
        try await client.decode(
            arguments: ["plan", "-f", "json"],
            expectedSchema: 2,
            lane: "refs-plan"
        )
    }

    public func show(path: String) async throws -> RefsShowResponse {
        try await client.decode(
            arguments: ["ref", "show", path, "-f", "json"],
            expectedSchema: 1,
            lane: "refs-show"
        )
    }

    public func code(path: String) async throws -> RefsCodeResponse {
        do {
            return try await client.decode(
                arguments: ["ref", "code", path, "-f", "json"],
                expectedSchema: 1,
                lane: "refs-code"
            )
        } catch let error as BobClientError {
            if case .processFailed(_, 2, _) = error {
                throw RefsFetchingError.unsupported
            }
            throw error
        }
    }

    public func links(path: String) async throws -> RefsLinksResponse {
        do {
            return try await client.decode(
                arguments: ["ref", "links", path, "-f", "json"],
                expectedSchema: 1,
                lane: "refs-links"
            )
        } catch let error as BobClientError {
            if case .processFailed(_, 2, _) = error {
                throw RefsFetchingError.unsupported
            }
            throw error
        }
    }

    public func scan() async throws -> RefsScanResponse {
        var arguments = ["ref", "scan", "-w", "-f", "json"]
        let sendAttended = !client.attendedFlagKnownUnsupported
        if sendAttended {
            arguments = ["ref", "scan", "-a", "-w", "-f", "json"]
        }
        return try await client.decodeReport(
            arguments: arguments,
            expectedSchema: 1,
            lane: "refs-scan",
            cancelsPreviousInLane: false,
            timeout: Self.scanTimeout,
            allowsGuardFallback: sendAttended
        )
    }

    public func rename(notePath: String, name: String) async throws -> RefsRenameResponse {
        try await client.decodeReport(
            arguments: ["ref", "rename", "-f", "json", "--", notePath, name],
            expectedSchema: 1,
            lane: "refs-rename",
            cancelsPreviousInLane: false,
            timeout: Self.renameTimeout
        )
    }

    public func linkToToday(
        notePath: String, selector: RefsTodayLinkSelector = .automatic, dryRun: Bool
    ) async throws -> RefsTodayLinkResponse {
        try await client.decodeReport(
            arguments: ["ref", "today", "-f", "json"] + (dryRun ? ["-d"] : [])
                + selector.arguments + ["--", notePath],
            expectedSchema: 1,
            lane: dryRun ? "refs-today-preview" : "refs-today",
            cancelsPreviousInLane: dryRun,
            timeout: dryRun ? BobProcessClient.defaultTimeout : Self.todayLinkTimeout
        )
    }

    public static let reparentPreviewLane = "refs-reparent-preview"
    public static let reparentLane = "refs-reparent"
    public static let reparentCapabilityLane = "refs-reparent-capability"

    /// One bounded mutation: Bob's own catalog budget for `ref reparent`.
    public static let reparentTimeout: TimeInterval = 120

    /// Probes `bob __catalog --protocol 1` on its own read lane and
    /// remembers definitive verdicts per executable identity. Version
    /// strings and capture-targets' `parent` never imply support.
    public func reparentCapability(recheck: Bool = false) async -> RefsReparentCapability {
        if recheck {
            reparentCapabilityCache.reset()
        }
        let client = client
        return await reparentCapabilityCache.resolve(
            identity: { client.identityToken },
            probe: {
                do {
                    let result = try await client.run(
                        arguments: RefsReparentCatalog.arguments,
                        lane: Self.reparentCapabilityLane,
                        cancelsPreviousInLane: false
                    )
                    return RefsReparentCatalog.capability(
                        exitStatus: result.exitStatus, stdout: result.stdout)
                } catch {
                    return .unknown
                }
            }
        )
    }

    public func reparent(
        notePath: String, route: String, dryRun: Bool
    ) async throws -> RefsReparentResponse {
        let arguments =
            ["ref", "reparent", "-o", "-f", "json"] + (dryRun ? ["-d"] : [])
            + ["--", notePath, route]
        return try await client.decodeReport(
            arguments: arguments,
            expectedSchema: 1,
            lane: dryRun ? Self.reparentPreviewLane : Self.reparentLane,
            cancelsPreviousInLane: dryRun,
            cancelsOnTaskCancellation: dryRun,
            timeout: dryRun ? BobProcessClient.defaultTimeout : Self.reparentTimeout
        )
    }

    public func moveBack(
        _ command: RefsReparentMoveBackCommand
    ) async throws -> RefsReparentResponse {
        try await client.decodeReport(
            arguments: command.arguments,
            expectedSchema: 1,
            lane: Self.reparentLane,
            cancelsPreviousInLane: false,
            cancelsOnTaskCancellation: false,
            timeout: Self.reparentTimeout
        )
    }

    /// Fast-forwards the local vault before a panel show or refresh.
    /// `bob vault-sync` returns quietly when the maintenance lock is held,
    /// so this never fights the 15 s LaunchAgent, a scan, or a rename.
    public func pull() async throws {
        let result = try await client.run(
            arguments: ["vault-sync", "-q"],
            lane: "refs-pull",
            cancelsPreviousInLane: false
        )
        guard result.exitStatus == 0 else {
            throw BobClientError.processFailed(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: result.stderr
            )
        }
    }

}
