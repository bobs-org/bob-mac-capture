import Foundation

/// A home type used to group rows in the scope picker.
public enum RefsScopeFilterPickerGroup: Int, Equatable, Sendable {
    case all
    case project
    case area
    case collection
}

/// Optional presentation details supplied by the app's cached capture targets.
/// Enrichment can label or search a route, but never creates a picker row.
public struct RefsScopeFilterEnrichment: Equatable, Sendable {
    public let title: String?
    public let kindBadge: String?
    public let aliases: [String]

    public init(title: String? = nil, kindBadge: String? = nil, aliases: [String] = []) {
        self.title = title
        self.kindBadge = kindBadge
        self.aliases = aliases
    }
}

/// A frozen row in the scope filter picker. The All row has no route;
/// other rows are selected and committed by their route key.
public struct RefsScopeFilterPickerRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let route: String?
    public let title: String
    public let kindBadge: String?
    public let crumb: [String]
    public let totalCount: Int
    public let openCount: Int
    public let closed: Bool
    public let group: RefsScopeFilterPickerGroup
    public let aliases: [String]

    fileprivate let routeKey: String?

    fileprivate init(
        route: String?,
        title: String,
        kindBadge: String?,
        crumb: [String],
        totalCount: Int,
        openCount: Int,
        closed: Bool,
        group: RefsScopeFilterPickerGroup,
        aliases: [String] = []
    ) {
        self.route = route
        self.title = title
        self.kindBadge = kindBadge
        self.crumb = crumb
        self.totalCount = totalCount
        self.openCount = openCount
        self.closed = closed
        self.group = group
        self.aliases = aliases
        if let route {
            let key = RefsScopeFilter.routeKey(
                for: route,
                ignoringMarkdownExtension: true
            )
            routeKey = key
            id = "route:\(key)"
        } else {
            routeKey = nil
            id = "all"
        }
    }

    public var isAll: Bool { route == nil }
    public var filter: RefsScopeFilter {
        guard let route else { return .all }
        return .route(route)
    }
}

/// The result of checking a committed picker route against a refreshed library.
public enum RefsScopeFilterPickerRevalidation: Equatable, Sendable {
    case present
    case vanished
}

/// Pure picker state for choosing a project, area, or legacy ref collection.
/// Rows and counts are frozen at construction; only the query and selection change.
public struct RefsScopeFilterPicker: Equatable, Sendable {
    public let kindScope: RefScope
    public let activeFilter: RefsScopeFilter
    public let rows: [RefsScopeFilterPickerRow]
    public private(set) var visibleRows: [RefsScopeFilterPickerRow]
    public private(set) var query = ""
    /// Nil is the pinned All row; other values are normalized route keys.
    public private(set) var selectedRouteKey: String?

    public var selectedRow: RefsScopeFilterPickerRow? {
        visibleRows.first { $0.routeKey == selectedRouteKey }
    }

    public init(
        items: [RefItem],
        kindScope: RefScope,
        activeFilter: RefsScopeFilter,
        enrichment: [String: RefsScopeFilterEnrichment] = [:]
    ) {
        self.kindScope = kindScope
        self.activeFilter = activeFilter
        let scopedItems = items.filter { kindScope.contains($0.kind) }.sorted { $0.id < $1.id }
        let bookProjects = Set(
            items.compactMap { $0.book?.project }.map {
                RefsScopeFilter.routeKey(for: $0, ignoringMarkdownExtension: true)
            })
        var candidates: [String: RouteCandidate] = [:]

        for item in scopedItems {
            let chain = item.parentChain ?? []
            for (index, entry) in chain.enumerated() {
                let key = RefsScopeFilter.routeKey(
                    for: entry.route,
                    ignoringMarkdownExtension: true
                )
                guard !key.isEmpty, !bookProjects.contains(key) else {
                    continue
                }
                if var candidate = candidates[key] {
                    if candidate.kind == nil {
                        candidate.route = entry.route
                        candidate.kind = entry.kind
                        candidate.closed = entry.closed
                        candidate.crumb = Array(chain.dropFirst(index + 1).map(\.route))
                        candidates[key] = candidate
                    }
                } else {
                    candidates[key] = RouteCandidate(
                        route: entry.route,
                        kind: entry.kind,
                        closed: entry.closed,
                        crumb: Array(chain.dropFirst(index + 1).map(\.route))
                    )
                }
            }
            if let parentRoute = item.parentRoute {
                let key = RefsScopeFilter.routeKey(
                    for: parentRoute,
                    ignoringMarkdownExtension: true
                )
                if !key.isEmpty, !bookProjects.contains(key), candidates[key] == nil {
                    candidates[key] = RouteCandidate(
                        route: parentRoute,
                        kind: nil,
                        closed: false,
                        crumb: []
                    )
                }
            }
        }

        let enrichmentsByRoute = Dictionary(
            enrichment.keys.sorted().compactMap { route -> (String, RefsScopeFilterEnrichment)? in
                let key = RefsScopeFilter.routeKey(
                    for: route,
                    ignoringMarkdownExtension: true
                )
                guard let value = enrichment[route] else { return nil }
                return (key, value)
            },
            uniquingKeysWith: { first, _ in first }
        )

        let openStates: Set<RefState> = [.reading, .next, .ready]
        let routeRows = candidates.compactMap { entry -> RefsScopeFilterPickerRow? in
            let (key, candidate) = entry
            let enrichment = enrichmentsByRoute[key]
            let members = scopedItems.filter {
                RefsScopeFilter.route(candidate.route).admits($0)
            }
            let details = candidate.kind.flatMap { Self.details(for: $0) }
            return RefsScopeFilterPickerRow(
                route: candidate.route,
                title: enrichment?.title.flatMap { $0.isEmpty ? nil : $0 } ?? candidate.route,
                kindBadge: enrichment?.kindBadge ?? details?.badge ?? candidate.kind,
                crumb: candidate.crumb,
                totalCount: members.count,
                openCount: members.filter { openStates.contains($0.state) }.count,
                closed: candidate.closed,
                group: details?.group ?? .collection,
                aliases: enrichment?.aliases ?? []
            )
        }
        let orderedRouteRows = routeRows.sorted(by: Self.rowComesBefore)
        let allRow = RefsScopeFilterPickerRow(
            route: nil,
            title: "All",
            kindBadge: nil,
            crumb: [],
            totalCount: scopedItems.count,
            openCount: scopedItems.filter { openStates.contains($0.state) }.count,
            closed: false,
            group: .all
        )
        rows = [allRow] + orderedRouteRows
        visibleRows = rows
        selectedRouteKey = nil
    }

    /// Replaces the query and selects its best real match. All remains pinned
    /// and visible, including when no real route matches.
    public mutating func editQuery(_ value: String) {
        query = value
        let tokens = Self.searchTokens(value)
        guard !tokens.isEmpty else {
            visibleRows = rows
            selectedRouteKey = nil
            return
        }
        visibleRows =
            [rows[0]]
            + rows.dropFirst().filter {
                Self.matchScore($0, tokens: tokens) != nil
            }
        selectedRouteKey =
            visibleRows.dropFirst().min { lhs, rhs in
                let left = Self.matchScore(lhs, tokens: tokens) ?? Int.max
                let right = Self.matchScore(rhs, tokens: tokens) ?? Int.max
                return left < right
            }?.routeKey
    }

    /// Selects a visible route by identity; nil selects All.
    @discardableResult
    public mutating func select(route: String?) -> Bool {
        guard let route else {
            selectedRouteKey = nil
            return true
        }
        let key = RefsScopeFilter.routeKey(
            for: route,
            ignoringMarkdownExtension: true
        )
        guard visibleRows.contains(where: { $0.routeKey == key }) else {
            return false
        }
        selectedRouteKey = key
        return true
    }

    /// Moves through visible rows with wraparound. Positive values move down.
    public mutating func moveSelection(by offset: Int) {
        guard !visibleRows.isEmpty, offset != 0 else { return }
        let current = visibleRows.firstIndex { $0.routeKey == selectedRouteKey } ?? 0
        let count = visibleRows.count
        let next = ((current + offset) % count + count) % count
        selectedRouteKey = visibleRows[next].routeKey
    }

    /// Resolves Return according to A4. A typed query with no real matches
    /// cannot accidentally clear the current filter.
    public func commit() -> RefsScopeFilterPickerCommit {
        let tokens = Self.searchTokens(query)
        if !tokens.isEmpty, visibleRows.count == 1 {
            return .none
        }
        guard let selectedRow else {
            return .none
        }
        guard let route = selectedRow.route else {
            if case .route = activeFilter {
                return .clear
            }
            return .close
        }
        if case .route(let activeRoute) = activeFilter,
            RefsScopeFilter.routeKey(for: activeRoute)
                == RefsScopeFilter.routeKey(for: route)
        {
            return .close
        }
        return .apply(route)
    }

    /// Checks a selected route against a newer snapshot without changing the
    /// picker’s frozen rows or counts.
    public func revalidate(
        route: String,
        items: [RefItem]
    ) -> RefsScopeFilterPickerRevalidation {
        items.contains(where: { RefsScopeFilter.route(route).admits($0) })
            ? .present
            : .vanished
    }

    private static func details(
        for kind: String
    ) -> (group: RefsScopeFilterPickerGroup, badge: String)? {
        switch kind.lowercased() {
        case "project":
            return (.project, "project")
        case "area":
            return (.area, "area")
        default:
            return nil
        }
    }

    private static func rowComesBefore(
        _ lhs: RefsScopeFilterPickerRow,
        _ rhs: RefsScopeFilterPickerRow
    ) -> Bool {
        if lhs.group != rhs.group {
            return lhs.group.rawValue < rhs.group.rawValue
        }
        if lhs.group == .project, lhs.closed != rhs.closed {
            return !lhs.closed
        }
        if lhs.openCount != rhs.openCount {
            return lhs.openCount > rhs.openCount
        }
        if lhs.totalCount != rhs.totalCount {
            return lhs.totalCount > rhs.totalCount
        }
        return (lhs.route ?? "") < (rhs.route ?? "")
    }

    private static func searchTokens(_ raw: String) -> [String] {
        normalizedSearch(raw).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func normalizedSearch(_ raw: String) -> String {
        raw.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        .replacingOccurrences(of: "_", with: " ")
        .lowercased()
    }

    private static func matchScore(
        _ row: RefsScopeFilterPickerRow,
        tokens: [String]
    ) -> Int? {
        let values = ([row.route, row.title].compactMap { $0 } + row.aliases)
            .map(normalizedSearch)
        let wholeQuery = tokens.joined(separator: " ")
        var score = 0
        for token in tokens {
            let qualities = values.compactMap { value -> Int? in
                if value == wholeQuery { return 0 }
                if value.hasPrefix(wholeQuery) { return 1 }
                if value.split(whereSeparator: \.isWhitespace).contains(where: {
                    $0.hasPrefix(token)
                }) {
                    return 2
                }
                return value.contains(token) ? 3 : nil
            }
            guard let best = qualities.min() else { return nil }
            score += best
        }
        return score
    }

    private struct RouteCandidate {
        var route: String
        var kind: String?
        var closed: Bool
        var crumb: [String]
    }
}

/// Return outcome for the scope filter picker.
public enum RefsScopeFilterPickerCommit: Equatable, Sendable {
    case clear
    case close
    case apply(String)
    case none
}
