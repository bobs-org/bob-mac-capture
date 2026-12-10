import Foundation

/// Kind header and empty state for a Bob-scoped `@<digit>` route menu.
/// Bob decides the scope, its rows, their order, and every replacement;
/// this type only names the menu ("Albums") and words the empty state from
/// Bob's `route_scope` label and decoded `query`. A newer Bob's
/// `description`, `broader`, and `legend` add a subtitle, a broader-digit
/// hint, and a digit legend; every word of them is Bob's, so the app keeps
/// no table of kinds or labels.
public struct CaptureRouteScopeMenuPresentation: Equatable, Sendable {
    /// One configured digit in the header legend.
    public struct LegendItem: Equatable, Sendable {
        public let key: String
        public let label: String
        /// The digit the user typed. Two digits may map to one kind; only
        /// the typed one is active.
        public let isActive: Bool

        public var text: String { "\(key) \(label)" }
    }

    /// The configured digit Bob matched (`1` for `@1z`).
    public let key: String
    /// Bob's scope kind: `album`, `notebook`, `prose`, a task-home kind
    /// (`leaf`, `root`, `project`, `area`), or a future kind.
    public let kind: String
    /// Header copy: Bob's label, or `@<digit>` when Bob sent none.
    public let title: String
    /// Bob's one-line description of what the scope offers, shown as a
    /// quiet subtitle. Nil on older Bob or when blank.
    public let description: String?
    /// Every configured scope in Bob's key order, the typed digit active.
    /// Empty on older Bob, which shows no legend.
    public let legend: [LegendItem]
    /// Bob's configured digit whose domain contains this one, named by the
    /// empty state's hint. Nil when Bob sends none.
    public let broader: CaptureCompletionRouteScopeLegendEntry?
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
        let description = scope.description?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.description = description?.isEmpty == false ? description : nil
        legend = scope.legend.compactMap { entry in
            let label = entry.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !entry.key.isEmpty, !label.isEmpty else {
                return nil
            }
            return LegendItem(key: entry.key, label: label, isActive: entry.key == scope.key)
        }
        if let broader = scope.broader,
            !broader.key.isEmpty,
            !broader.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            self.broader = broader
        } else {
            self.broader = nil
        }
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

    /// Hint under the empty state that names Bob's broader digit
    /// (`Try @6 for Projects`). Nil while rows show or without `broader`.
    public var broaderHint: String? {
        guard isEmpty, let broader else {
            return nil
        }
        let label = broader.label.trimmingCharacters(in: .whitespacesAndNewlines)
        return "Try @\(broader.key) for \(label)"
    }

    /// Footer under the empty state. Bob refuses to capture an unresolved
    /// scope, so the hint names the way back to rows instead of "⏎ capture".
    public static let emptyStateFooterHint = "⌫ to widen the search"

    /// Separator between legend entries (`4 Leaf projects · 5 Root notes`).
    public static let legendSeparator = " · "

    /// The legend as one line of plain text.
    public var legendText: String {
        legend.map(\.text).joined(separator: Self.legendSeparator)
    }

    /// Spoken legend: every configured digit, the typed one marked current.
    public var legendAccessibilityLabel: String? {
        guard !legend.isEmpty else {
            return nil
        }
        let entries = legend.map { item in
            item.isActive ? "\(item.text), current" : item.text
        }
        return "Route scopes: " + entries.joined(separator: "; ")
    }

    /// VoiceOver names the filter (label plus Bob's description) and then
    /// the result count, or the empty state and its broader hint.
    public var accessibilityLabel: String {
        let filter = [title + " menu", description].compactMap { $0 }.joined(separator: ", ")
        if let emptyStateText {
            return [filter, emptyStateText, broaderHint].compactMap { $0 }
                .joined(separator: ", ")
        }
        return "\(filter), \(rowCount) result\(rowCount == 1 ? "" : "s")"
    }
}
