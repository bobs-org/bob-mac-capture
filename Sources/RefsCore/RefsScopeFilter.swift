import Foundation

/// A local, additive filter by the route of a reference's home.
public enum RefsScopeFilter: Equatable, Sendable {
    case all
    case route(String)

    public init(route: String) {
        self = .route(route)
    }

    /// True when the route is the exact direct parent or one of bob's
    /// reported ancestors. Route comparison is ASCII case-insensitive.
    public func admits(_ item: RefItem) -> Bool {
        guard case .route(let route) = self else {
            return true
        }
        let wanted = Self.routeKey(for: route)
        if let parentRoute = item.parentRoute,
            Self.routeKey(for: parentRoute) == wanted
        {
            return true
        }
        return item.parentChain?.contains {
            Self.routeKey(for: $0.route) == wanted
        } ?? false
    }

    /// Shared ASCII-folded route identity. The picker may ignore one
    /// trailing `.md` for display-row deduplication; membership never does.
    public static func routeKey(
        for route: String,
        ignoringMarkdownExtension: Bool = false
    ) -> String {
        let folded = String(
            String.UnicodeScalarView(
                route.unicodeScalars.map { scalar in
                    guard (65...90).contains(scalar.value) else {
                        return scalar
                    }
                    return UnicodeScalar(scalar.value + 32)!
                })
        )
        guard ignoringMarkdownExtension, folded.hasSuffix(".md") else {
            return folded
        }
        return String(folded.dropLast(3))
    }
}
