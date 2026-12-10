import Foundation

/// Capture-language revision the Mac requires before it will submit.
/// Grammar 15 adds merge-in `<` captures. `schema_version` stays 1.
public enum CaptureGrammarGate: Sendable {
    public static let minimumRevision = 15

    /// Exact copy shown when `capture-parse` grammar is missing or too low.
    public static let blockedMessage = "Update bob to merge tasks with <"

    /// True when Bob reported a revision this client can capture with.
    /// A missing value is incompatible: the gate cannot tell an older Bob
    /// from a failed parse.
    public static func isCompatible(_ grammar: Int?) -> Bool {
        guard let grammar else {
            return false
        }
        return grammar >= minimumRevision
    }

    /// Grammar 46 admits configured `@<digit>` route scopes. Bob reports
    /// a `route_scope` span and answers its menu with `route_scope`.
    public static let routeScopeRevision = 46

    /// True when Bob's reported revision carries route scopes. The kind
    /// header, empty state, and scoped continuations present only then.
    public static func supportsRouteScopes(_ grammar: Int?) -> Bool {
        guard let grammar else {
            return false
        }
        return grammar >= routeScopeRevision
    }
}
