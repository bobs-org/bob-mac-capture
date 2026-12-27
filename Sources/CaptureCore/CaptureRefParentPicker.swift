import Foundation

/// One parent-picker row, either from a new Bob `ref_parent_required`
/// payload or synthesized from an older Bob queued-default dry run.
public struct CaptureRefParentPickerItem: Equatable, Sendable {
    public let item: Int
    public let url: String
    public let display: String
    public let verdict: String
    public let line: Int
    public let insertAt: Int?
    /// True for an older Bob's single-item queued-default path: splice at
    /// the end of the draft. False for a new-Bob template row, which is
    /// not pickable.
    public let spliceAtEnd: Bool

    public init(
        item: Int,
        url: String,
        display: String,
        verdict: String,
        line: Int,
        insertAt: Int?,
        spliceAtEnd: Bool
    ) {
        self.item = item
        self.url = url
        self.display = display
        self.verdict = verdict
        self.line = line
        self.insertAt = insertAt
        self.spliceAtEnd = spliceAtEnd
    }

    public var isPickable: Bool {
        insertAt != nil || spliceAtEnd
    }

    /// The same row without Bob's offset, so it cannot be picked.
    var withoutInsertOffset: CaptureRefParentPickerItem {
        CaptureRefParentPickerItem(
            item: item, url: url, display: display, verdict: verdict, line: line,
            insertAt: nil, spliceAtEnd: false)
    }

    public func spliceOffset(in draft: String) -> Int? {
        if let insertAt {
            return insertAt
        }
        if spliceAtEnd {
            return draft.utf8.count
        }
        return nil
    }
}

/// Pure parent-picker state: cached area/project rows, a filter, a
/// highlight, and the remaining queued-ref items. Bob still owns grammar,
/// preview, and vault writes.
public struct CaptureRefParentPickerState: Equatable, Sendable {
    public var draft: String
    public var items: [CaptureRefParentPickerItem]
    public var cursor: Int
    public var filterText: String
    public var highlightedRoute: String?
    public var orderedTargets: [CaptureTarget]
    public var openAfterCapture: Bool
    public var copyTaskText: Bool
    /// Bob's teaching message, shown when the current item has no usable
    /// offset: a template row (`insert_at` is null and not an older-Bob
    /// end-of-draft splice), or a draft whose bytes Bob read differently.
    public var templateRefusalMessage: String?
    /// Set when the card asks about an agent task instead of a queued URL.
    /// `items` is then empty and the row count is the number of homes.
    public var agent: CaptureAgentHomeState?
    /// The second line of each home's row, by route.
    public internal(set) var homeDetails: [String: String] = [:]

    public init(
        draft: String,
        items: [CaptureRefParentPickerItem],
        cursor: Int = 0,
        filterText: String = "",
        highlightedRoute: String? = nil,
        orderedTargets: [CaptureTarget] = [],
        openAfterCapture: Bool = false,
        copyTaskText: Bool = false,
        templateRefusalMessage: String? = nil
    ) {
        self.draft = draft
        self.items = items
        self.cursor = min(max(cursor, 0), max(items.count - 1, 0))
        self.filterText = filterText
        self.highlightedRoute = highlightedRoute
        self.orderedTargets = orderedTargets
        self.openAfterCapture = openAfterCapture
        self.copyTaskText = copyTaskText
        self.templateRefusalMessage = templateRefusalMessage
        if self.highlightedRoute == nil {
            self.highlightedRoute = filteredTargets.first?.route
        }
    }

    public var currentItem: CaptureRefParentPickerItem? {
        guard !items.isEmpty, cursor >= 0, cursor < items.count else {
            return nil
        }
        return items[cursor]
    }

    public var remainingItems: ArraySlice<CaptureRefParentPickerItem> {
        guard cursor >= 0, cursor < items.count else {
            return items[...]
        }
        return items[cursor...]
    }

    public var remainingPickable: [CaptureRefParentPickerItem] {
        remainingItems.filter(\.isPickable)
    }

    public var currentIsTemplate: Bool {
        guard let currentItem else {
            return false
        }
        return !currentItem.isPickable
    }

    public var filteredTargets: [CaptureTarget] {
        CaptureRefFileUnder.rankedSuppliedTargets(orderedTargets, query: filterText)
    }

    public var highlightedTarget: CaptureTarget? {
        let filtered = filteredTargets
        if let highlightedRoute,
            let match = filtered.first(where: { $0.route == highlightedRoute })
        {
            return match
        }
        return filtered.first
    }

    public var contextLine: String {
        if let agent {
            return agent.contextLine
        }
        if currentIsTemplate, let templateRefusalMessage, !templateRefusalMessage.isEmpty {
            return templateRefusalMessage
        }
        guard let item = currentItem else {
            return CaptureRefFileUnder.needsHomeStatus
        }
        if items.count > 1 {
            return "\(item.display) · \(cursor + 1) of \(items.count)"
        }
        return item.display
    }

    public mutating func applyFilter(_ query: String) {
        filterText = query
        highlightedRoute = highlightedTarget?.route ?? filteredTargets.first?.route
    }

    public mutating func applyInitialHighlight() {
        highlightedRoute = filteredTargets.first?.route
    }

    public mutating func moveHighlight(by delta: Int) {
        let filtered = filteredTargets
        guard !filtered.isEmpty else {
            highlightedRoute = nil
            return
        }
        let currentIndex =
            highlightedRoute.flatMap { route in
                filtered.firstIndex(where: { $0.route == route })
            } ?? 0
        let next = (currentIndex + delta).modulo(filtered.count)
        highlightedRoute = filtered[next].route
    }

    public func spliceCurrent(route: String) -> String? {
        guard let item = currentItem, item.isPickable,
            let offset = item.spliceOffset(in: draft)
        else {
            return nil
        }
        return CaptureRefFileUnder.splice(
            insertion: CaptureRefFileUnder.insertionText(route: route),
            atUTF8Offset: offset,
            into: draft
        )
    }

    public func spliceRemaining(route: String) -> String? {
        let insertion = CaptureRefFileUnder.insertionText(route: route)
        let offsets = remainingPickable.compactMap { $0.spliceOffset(in: draft) }
        guard !offsets.isEmpty else {
            return nil
        }
        return CaptureRefFileUnder.spliceDescending(
            insertion: insertion,
            atUTF8Offsets: offsets,
            into: draft
        )
    }

    /// Advance to the next remaining item after splicing the current one.
    /// Returns false when no items remain.
    @discardableResult
    public mutating func advanceAfterCurrent() -> Bool {
        guard cursor + 1 < items.count else {
            return false
        }
        cursor += 1
        filterText = ""
        applyInitialHighlight()
        return true
    }
}

extension Int {
    fileprivate func modulo(_ modulus: Int) -> Int {
        guard modulus > 0 else {
            return 0
        }
        let remainder = self % modulus
        return remainder >= 0 ? remainder : remainder + modulus
    }
}
