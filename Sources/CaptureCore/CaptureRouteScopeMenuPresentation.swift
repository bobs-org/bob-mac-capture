import Foundation

/// Kind header and empty state for a Bob-scoped `@<digit>` route menu.
/// Bob decides the scope, its rows, their order, and every replacement;
/// this type only names the menu ("Albums") and words the empty state from
/// Bob's `route_scope` label and decoded `query`.
public struct CaptureRouteScopeMenuPresentation: Equatable, Sendable {
    /// The configured digit Bob matched (`1` for `@1z`).
    public let key: String
    /// Bob's scope kind: `album`, `notebook`, `prose`, or a future kind.
    public let kind: String
    /// Header copy: Bob's label, or `@<digit>` when Bob sent none.
    public let title: String
    /// Bob's decoded query after the digit (`z` for `@1z`).
    public let query: String
    public let rowCount: Int

    /// Builds the presentation for a scoped `route` response on a Bob that
    /// reports grammar 46 or later. Nil for unscoped menus, other contexts,
    /// and older or missing grammar, which keep today's plain route list.
    public init?(response: CaptureCompletionResponse) {
        guard response.context == "route",
            let scope = response.routeScope,
            CaptureGrammarGate.supportsRouteScopes(response.grammar)
        else {
            return nil
        }
        key = scope.key
        kind = scope.kind
        let label = scope.label.trimmingCharacters(in: .whitespacesAndNewlines)
        title = label.isEmpty ? "@\(scope.key)" : label
        query = response.query ?? ""
        rowCount = response.candidates.count
    }

    public var isEmpty: Bool { rowCount == 0 }

    /// One-line empty state: Bob answered the scope with zero rows, either
    /// because the kind has no notes or because nothing matches the query.
    public var emptyStateText: String? {
        guard isEmpty else {
            return nil
        }
        let noun = title.lowercased()
        if query.isEmpty {
            return "No \(noun) in this vault"
        }
        return "No \(noun) match “\(query)”"
    }

    /// Footer under the empty state. Bob refuses to capture an unresolved
    /// scope, so the hint names the way back to rows instead of "⏎ capture".
    public static let emptyStateFooterHint = "⌫ to widen the search"

    public var accessibilityLabel: String {
        if let emptyStateText {
            return "\(title) menu, \(emptyStateText)"
        }
        return "\(title) menu, \(rowCount) result\(rowCount == 1 ? "" : "s")"
    }
}
