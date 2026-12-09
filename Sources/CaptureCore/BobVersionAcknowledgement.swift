import Foundation

/// Pure state machine for highlighting a changed bob version the first time
/// the panel shows it. No timers.
public struct BobVersionAcknowledgement: Equatable, Sendable {
    public private(set) var acknowledged: String?
    public private(set) var isUpdated = false
    private var isPanelVisible = false
    private var current: String?
    private var presentedUpdated = false

    public init(acknowledged: String? = nil) {
        self.acknowledged = acknowledged
    }

    /// Apply a newly read version (or nil for unknown). A nil version is never
    /// updated and leaves the acknowledged value alone. The first run with
    /// nothing persisted acknowledges silently.
    public mutating func publish(version: String?) {
        current = version
        guard let version else {
            isUpdated = false
            presentedUpdated = false
            return
        }
        if acknowledged == nil {
            acknowledged = version
            isUpdated = false
            presentedUpdated = false
            return
        }
        isUpdated = version != acknowledged
        if isUpdated && isPanelVisible {
            presentedUpdated = true
        }
        if !isUpdated {
            presentedUpdated = false
        }
    }

    public mutating func panelShown() {
        isPanelVisible = true
        if isUpdated, current != nil {
            presentedUpdated = true
        }
    }

    /// Ends a show. When this show presented an updated version, returns that
    /// version so the store can persist it as acknowledged.
    public mutating func panelHidden() -> String? {
        isPanelVisible = false
        defer { presentedUpdated = false }
        guard presentedUpdated, isUpdated, let current else {
            return nil
        }
        acknowledged = current
        isUpdated = false
        return current
    }
}
