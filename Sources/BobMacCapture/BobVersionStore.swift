import CaptureCore
import Combine
import Foundation

/// Why the independent bob-version lane was read.
public enum BobVersionRefreshReason: Equatable, Sendable {
    case launch
    case show
    case recheck
}

/// In-memory, identity-keyed `bob --version` report. It uses its own
/// non-cancelling process lane and never delays agenda or capture work.
@MainActor
public final class BobVersionStore: ObservableObject {
    public static let acknowledgedVersionDefaultsKey = "bobVersionAcknowledged"

    @Published public private(set) var presentation = CapturePanelTitlePresentation.unresolved
    @Published public private(set) var settingsLabel = "Not resolved"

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
                currentVersion = nil
                acknowledgement.publish(version: nil)
                rebuildPresentation()
            }
        }
    }

    private var state = CaptureAgendaRefreshState()
    private var acknowledgement: BobVersionAcknowledgement
    private var cachedIdentity: String?
    private var currentVersion: String?
    private var lastReadFailed = true
    private var isPanelVisible = false
    private var identityCheckRunning = false
    private var pendingReason: BobVersionRefreshReason?
    private let defaults: UserDefaults

    public init(
        processClient: BobProcessClient? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.processClient = processClient
        self.defaults = defaults
        let acknowledged = defaults.string(forKey: Self.acknowledgedVersionDefaultsKey)
        acknowledgement = BobVersionAcknowledgement(acknowledged: acknowledged)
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
            acknowledgement.panelShown()
            rebuildPresentation()
            refresh(reason: .show)
        } else if let version = acknowledgement.panelHidden() {
            persistAcknowledged(version)
            rebuildPresentation()
        }
    }

    /// Reads at launch, Recheck Bob, and a panel show whose identity
    /// changed or whose last read failed.
    public func refresh(reason: BobVersionRefreshReason) {
        guard let client = processClient else {
            currentVersion = nil
            acknowledgement.publish(version: nil)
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
        if failed {
            currentVersion = nil
        } else {
            currentVersion = version
        }
        let previousAcknowledged = acknowledgement.acknowledged
        acknowledgement.publish(version: failed ? nil : version)
        if acknowledgement.acknowledged != previousAcknowledged,
            let acknowledged = acknowledgement.acknowledged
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
        let resolved = processClient != nil
        let next = CapturePanelTitlePresentation(
            version: resolved ? currentVersion : nil,
            resolved: resolved,
            updated: acknowledgement.isUpdated
        )
        if presentation != next {
            presentation = next
        }
        let label: String
        if !resolved {
            label = "Not resolved"
        } else if let version = currentVersion {
            label = "bob \(version)"
        } else {
            label = "Unknown"
        }
        if settingsLabel != label {
            settingsLabel = label
        }
    }
}
