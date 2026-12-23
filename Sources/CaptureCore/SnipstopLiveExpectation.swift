/// What the app's own catalogs must show before a saved snippet counts as live.
///
/// The digest snipstop wrote is the export's `revision`, so this is an exact match and
/// not a guess from timing.
public struct SnipstopLiveExpectation: Sendable, Equatable {
    public let trigger: String
    /// `SnipstopSaveReply.savedRevision`.
    public let revision: String
    /// Whether the capture catalog has to list it too. It omits some snippets, such as
    /// ones with more than one line.
    public let isInCaptureCatalog: Bool

    public init(trigger: String, revision: String, isInCaptureCatalog: Bool) {
        self.trigger = trigger
        self.revision = revision
        self.isInCaptureCatalog = isInCaptureCatalog
    }

    /// `sase` lists every snippet the app can save, in both scopes.
    public func isMet(
        capture: SnipstopCatalogSnapshot, sase: SnipstopCatalogSnapshot
    ) -> Bool {
        lists(sase) && (!isInCaptureCatalog || lists(capture))
    }

    private func lists(_ snapshot: SnipstopCatalogSnapshot) -> Bool {
        snapshot.revision == revision
            && snapshot.wordEntriesByTrigger[trigger]?.canonical == trigger
    }
}
