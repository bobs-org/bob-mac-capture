import CaptureCore
import Combine
import Foundation

/// Why the independent bob-version lane was read.
public enum BobVersionRefreshReason: Equatable, Sendable {
    case launch
    case show
    case recheck
}

/// In-memory, identity-keyed `bob --version` report plus the running app's
/// stamped identity. The bob lane uses its own non-cancelling process lane
/// and never delays agenda or capture work. The app's own version is read once
/// at launch and held for the life of the process; the title does not show it.
@MainActor
public final class BobVersionStore: ObservableObject {
    private typealias Title = CapturePanelTitlePresentation
    public static let acknowledgedVersionDefaultsKey = "bobVersionAcknowledged"

    @Published public private(set) var presentation: CapturePanelTitlePresentation
    @Published public private(set) var settingsLabel = "Not resolved"
    /// The running app's build, for Settings › Bob and Copy Versions.
    public let app: CapturePanelTitlePresentation.Half

    /// The client this lane reads from. Replacing it retires in-flight
    /// results; `reset()` then clears the identity cache and re-reads.
    public var processClient: BobProcessClient? {
        didSet {
            guard processClient !== oldValue else {
                return
            }
            state.invalidateInFlight()
            identityCheckRunning = false
            if processClient == nil {
                cachedIdentity = nil
                lastReadFailed = true
                cliHasCompletedRead = false
                currentVersion = nil
                cliAcknowledgement.publish(version: nil)
            }
            // A bob found after "not found" is pending until its first read
            // lands; replacing one bob with another holds the last version.
            rebuildPresentation()
        }
    }

    private var state = CaptureAgendaRefreshState()
    private var cliAcknowledgement: BobVersionAcknowledgement
    private var cachedIdentity: String?
    private var currentVersion: String?
    private var lastReadFailed = true
    private var cliHasCompletedRead = false
    private var isPanelVisible = false
    private var identityCheckRunning = false
    private var pendingReason: BobVersionRefreshReason?
    private let defaults: UserDefaults

    public init(
        processClient: BobProcessClient? = nil,
        defaults: UserDefaults = .standard,
        appVersion: String? = AppVersion.current
    ) {
        self.processClient = processClient
        self.defaults = defaults
        app = Title.appHalf(
            state: appVersion != nil ? .known : .unknown, version: appVersion, updated: false)
        let acknowledged = defaults.string(forKey: Self.acknowledgedVersionDefaultsKey)
        cliAcknowledgement = BobVersionAcknowledgement(acknowledged: acknowledged)
        presentation = CapturePanelTitlePresentation(
            cli: Title.cliHalf(state: .pending, version: nil, updated: false))
        rebuildPresentation()
    }

    /// The panel reports visibility through CapturePanelModel. A show
    /// re-reads only when the executable identity changed or the last
    /// read failed. Identity stat and spawn run in a background task.
    public func panelVisibilityDidChange(_ visible: Bool) {
        guard visible != isPanelVisible else {
            return
        }
        isPanelVisible = visible
        if visible {
            cliAcknowledgement.panelShown()
            rebuildPresentation()
            refresh(reason: .show)
        } else if let version = cliAcknowledgement.panelHidden() {
            persistAcknowledged(version)
            rebuildPresentation()
        }
    }

    /// Reads at launch, Recheck Bob, and a panel show whose identity
    /// changed or whose last read failed.
    public func refresh(reason: BobVersionRefreshReason) {
        guard let client = processClient else {
            currentVersion = nil
            cliAcknowledgement.publish(version: nil)
            rebuildPresentation()
            return
        }
        if identityCheckRunning || state.isRefreshing {
            pendingReason = reason
            return
        }
        identityCheckRunning = true
        Task { [weak self, client] in
            let identity = await Self.identityToken(of: client)
            await MainActor.run {
                self?.finishIdentityCheck(
                    client: client,
                    identity: identity,
                    reason: reason
                )
            }
        }
    }

    /// Clears the identity cache before Recheck Bob and re-reads. The
    /// last shown version is held until the new read lands or fails.
    public func reset() {
        cachedIdentity = nil
        lastReadFailed = true
        state.reset()
        identityCheckRunning = false
        pendingReason = nil
        refresh(reason: .recheck)
    }

    private static func identityToken(of client: BobProcessClient) async -> String {
        await Task.detached(priority: .utility) {
            client.identityToken
        }.value
    }

    private func finishIdentityCheck(
        client: BobProcessClient,
        identity: String,
        reason: BobVersionRefreshReason
    ) {
        identityCheckRunning = false
        guard processClient === client else {
            drainPending()
            return
        }
        if cachedIdentity == identity, !lastReadFailed {
            drainPending()
            return
        }
        guard let generation = state.begin() else {
            pendingReason = reason
            return
        }
        Task { [weak self, client] in
            let version: String?
            let failed: Bool
            do {
                let parsed = try await client.bobVersion()
                version = parsed
                failed = parsed == nil
            } catch {
                version = nil
                failed = true
            }
            await MainActor.run {
                self?.finishRead(
                    client: client,
                    identity: identity,
                    version: version,
                    failed: failed,
                    generation: generation
                )
            }
        }
    }

    private func finishRead(
        client: BobProcessClient,
        identity: String,
        version: String?,
        failed: Bool,
        generation: UInt64
    ) {
        let completion = state.end(generation: generation)
        guard completion != .discarded else {
            drainPending()
            return
        }
        guard processClient === client else {
            drainPending()
            return
        }
        cachedIdentity = identity
        lastReadFailed = failed
        cliHasCompletedRead = true
        if failed {
            currentVersion = nil
        } else {
            currentVersion = version
        }
        let previousAcknowledged = cliAcknowledgement.acknowledged
        cliAcknowledgement.publish(version: failed ? nil : version)
        if cliAcknowledgement.acknowledged != previousAcknowledged,
            let acknowledged = cliAcknowledgement.acknowledged
        {
            persistAcknowledged(acknowledged)
        }
        rebuildPresentation()
        if completion == .followUp {
            refresh(reason: pendingReason ?? .show)
            pendingReason = nil
        } else {
            drainPending()
        }
    }

    private func drainPending() {
        guard let pending = pendingReason else {
            return
        }
        pendingReason = nil
        refresh(reason: pending)
    }

    private func persistAcknowledged(_ version: String) {
        defaults.set(version, forKey: Self.acknowledgedVersionDefaultsKey)
    }

    private func rebuildPresentation() {
        let cliHalf: CapturePanelTitlePresentation.Half
        if processClient == nil {
            cliHalf = Title.cliHalf(state: .notFound, version: nil, updated: false)
        } else if let version = currentVersion {
            cliHalf = Title.cliHalf(
                state: .known,
                version: version,
                updated: cliAcknowledgement.isUpdated
            )
        } else if !cliHasCompletedRead {
            cliHalf = Title.cliHalf(state: .pending, version: nil, updated: false)
        } else {
            cliHalf = Title.cliHalf(
                state: .unknown,
                version: nil,
                updated: cliAcknowledgement.isUpdated
            )
        }
        let next = CapturePanelTitlePresentation(cli: cliHalf)
        if presentation != next {
            presentation = next
        }
        let label = CaptureSettingsVersions.rowText(for: next.cli)
        if settingsLabel != label {
            settingsLabel = label
        }
    }
}
