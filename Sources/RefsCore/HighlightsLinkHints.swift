import Foundation

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// The two link-hint modes. `f` opens every supported target and `F` only
/// offers web links for opening in a background browser tab.
public enum HighlightsLinkHintMode: Equatable, Sendable {
    case foreground
    case backgroundTab
}

/// A resolved destination for one visible PDF link annotation.
public enum HighlightsLinkTarget: Equatable, Sendable {
    case web(URL)
    case externalApp(URL)
    case internalGoTo(pageIndex: Int, normalizedY: CGFloat?)
    case remotePDF(filePath: String, pageIndex: Int?)

    /// Parses only absolute, supported URLs. Relative paths and unsafe schemes
    /// are intentionally omitted from the hint set.
    public static func classify(urlString: String) -> HighlightsLinkTarget? {
        guard let url = HighlightsLinkHintsURL.validated(urlString) else {
            return nil
        }
        switch url.scheme?.lowercased() {
        case "http", "https":
            return .web(url)
        case "obsidian", "mailto", "tel", "highlights":
            return .externalApp(url)
        default:
            return nil
        }
    }

    public var isWebLink: Bool {
        if case .web = self { return true }
        return false
    }

    public func isEligible(in mode: HighlightsLinkHintMode) -> Bool {
        switch mode {
        case .foreground:
            return true
        case .backgroundTab:
            return isWebLink
        }
    }
}

/// Input from one PDF link annotation after it has been projected and clipped
/// to the visible Highlights viewport.
public struct HighlightsLinkHintAnnotation: Equatable, Sendable {
    public let id: String
    public let pageIndex: Int
    public let target: HighlightsLinkTarget
    public let rect: CGRect
    public let linkText: String?

    public init(
        id: String = "",
        pageIndex: Int,
        target: HighlightsLinkTarget,
        rect: CGRect,
        linkText: String? = nil
    ) {
        self.id = id
        self.pageIndex = pageIndex
        self.target = target
        self.rect = rect
        self.linkText = linkText
    }
}

/// One coalesced, laid-out target. The rectangles retain every wrapped segment
/// so the overlay can wash the whole link while placing one badge.
public struct HighlightsLinkHint: Equatable, Sendable {
    public let id: String
    public let pageIndex: Int
    public let target: HighlightsLinkTarget
    public let code: String
    public let highlightRects: [CGRect]
    public let badgeFrame: CGRect
    /// The clamped default badge origin; the overlay uses it as the leader tick
    /// endpoint when collision handling moves the badge.
    public let anchorPoint: CGPoint
    public let needsLeaderTick: Bool
    public let linkText: String?

    public init(
        id: String,
        pageIndex: Int,
        target: HighlightsLinkTarget,
        code: String,
        highlightRects: [CGRect],
        badgeFrame: CGRect,
        anchorPoint: CGPoint,
        needsLeaderTick: Bool,
        linkText: String?
    ) {
        self.id = id
        self.pageIndex = pageIndex
        self.target = target
        self.code = code
        self.highlightRects = highlightRects
        self.badgeFrame = badgeFrame
        self.anchorPoint = anchorPoint
        self.needsLeaderTick = needsLeaderTick
        self.linkText = linkText
    }
}

public struct HighlightsLinkHintsLayout: Equatable, Sendable {
    public let hints: [HighlightsLinkHint]
    public let totalEligible: Int
    public let overflowCount: Int

    public init(hints: [HighlightsLinkHint], totalEligible: Int, overflowCount: Int) {
        self.hints = hints
        self.totalEligible = totalEligible
        self.overflowCount = overflowCount
    }
}

/// Portable geometry and layout for Highlights link hints. Rectangles use
/// Quartz screen coordinates, whose origin is at the top left.
public enum HighlightsLinkHintsGeometry {
    public static let alphabet = [
        "S", "A", "D", "F", "J", "K", "L", "E", "W", "C", "M", "P", "G", "H",
    ]
    public static let maximumVisibleTargets = 196
    public static let badgeHeight: CGFloat = 17.5
    public static let singleLetterBadgeWidth: CGFloat = 18
    public static let doubleLetterBadgeWidth: CGFloat = 25
    public static let viewportMargin: CGFloat = 4
    public static let collisionGap: CGFloat = 2

    /// Returns the prefix-free codebook for `count` targets. One-letter codes
    /// remain assigned to the alphabet suffix; two-letter codes use the first
    /// `prefixCount` letters as prefixes, each followed by the full alphabet.
    public static func getLinkHintLetters(for count: Int) -> [String] {
        guard count > 0 else { return [] }
        let cappedCount = min(maximumVisibleTargets, count)
        let prefixCount = min(
            alphabet.count,
            max(0, Int(ceil(Double(cappedCount - alphabet.count) / 13.0)))
        )
        let oneLetterCodes = alphabet.dropFirst(prefixCount).map { $0 }
        let twoLetterCodes = alphabet.prefix(prefixCount).flatMap { prefix in
            alphabet.map { prefix + $0 }
        }
        return Array((oneLetterCodes + twoLetterCodes).prefix(cappedCount))
    }

    /// Applies PDF page rotation to a crop box and annotation in PDF's Y-up
    /// user space, projects the result onto the AX page frame, and clips to the
    /// visible scroll area. Unsupported angles and invalid geometry fail closed.
    public static func project(
        annotationBounds: CGRect,
        cropBox: CGRect,
        rawRotation: Int,
        pageFrame: CGRect,
        viewport: CGRect
    ) -> CGRect? {
        let crop = cropBox.standardized
        let bounds = annotationBounds.standardized
        let page = pageFrame.standardized
        let visible = viewport.standardized
        guard isUsable(crop), isUsable(bounds), isUsable(page), isUsable(visible),
            crop.width > 0, crop.height > 0, page.width > 0, page.height > 0
        else {
            return nil
        }

        let rotation = ((rawRotation % 360) + 360) % 360
        guard [0, 90, 180, 270].contains(rotation) else { return nil }
        let cropWidth = crop.width
        let cropHeight = crop.height
        let displayWidth = rotation == 90 || rotation == 270 ? cropHeight : cropWidth
        let displayHeight = rotation == 90 || rotation == 270 ? cropWidth : cropHeight

        let corners = [
            CGPoint(x: bounds.minX, y: bounds.minY),
            CGPoint(x: bounds.minX, y: bounds.maxY),
            CGPoint(x: bounds.maxX, y: bounds.minY),
            CGPoint(x: bounds.maxX, y: bounds.maxY),
        ].map { point in
            rotatedPoint(
                CGPoint(x: point.x - crop.minX, y: point.y - crop.minY),
                rotation: rotation,
                cropWidth: cropWidth,
                cropHeight: cropHeight
            )
        }
        guard let minX = corners.map(\.x).min(), let maxX = corners.map(\.x).max(),
            let minY = corners.map(\.y).min(), let maxY = corners.map(\.y).max()
        else {
            return nil
        }

        let projected = CGRect(
            x: page.minX + (minX / displayWidth) * page.width,
            y: page.minY + ((displayHeight - maxY) / displayHeight) * page.height,
            width: ((maxX - minX) / displayWidth) * page.width,
            height: ((maxY - minY) / displayHeight) * page.height
        )
        return clipped(projected, to: visible, minimumWidth: 6, minimumHeight: 5)
    }

    /// Converts a Quartz global frame into AppKit's bottom-left screen space.
    public static func appKitFrame(fromQuartz quartzRect: CGRect, primaryScreenHeight: CGFloat)
        -> CGRect
    {
        let rect = quartzRect.standardized
        guard isUsable(rect), primaryScreenHeight.isFinite else { return .zero }
        return CGRect(
            x: rect.minX,
            y: primaryScreenHeight - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    /// Builds stable hint codes, coalesces nearby wrapped annotations, caps the
    /// visible set, and places badges with a deterministic 2D collision pass.
    public static func layout(
        annotations: [HighlightsLinkHintAnnotation],
        viewport: CGRect,
        mode: HighlightsLinkHintMode = .foreground
    ) -> HighlightsLinkHintsLayout {
        let visible = viewport.standardized
        guard isUsable(visible), visible.width > 0, visible.height > 0 else {
            return HighlightsLinkHintsLayout(hints: [], totalEligible: 0, overflowCount: 0)
        }

        let clippedAnnotations = annotations.compactMap {
            annotation -> HighlightsLinkHintAnnotation? in
            guard annotation.pageIndex >= 0, annotation.target.isEligible(in: mode),
                let rect = clipped(
                    annotation.rect.standardized,
                    to: visible,
                    minimumWidth: 6,
                    minimumHeight: 5
                )
            else {
                return nil
            }
            return HighlightsLinkHintAnnotation(
                id: annotation.id,
                pageIndex: annotation.pageIndex,
                target: annotation.target,
                rect: rect,
                linkText: annotation.linkText
            )
        }.sorted(by: readingOrder)

        let groups = coalesce(clippedAnnotations)
        let total = groups.count
        let overflow = max(0, total - maximumVisibleTargets)
        let visibleGroups = Array(groups.prefix(maximumVisibleTargets))
        let codes = getLinkHintLetters(for: visibleGroups.count)
        var placed: [CGRect] = []
        var hints: [HighlightsLinkHint] = []
        hints.reserveCapacity(visibleGroups.count)

        for (index, group) in visibleGroups.enumerated() {
            let code = codes[index]
            let width = code.count == 1 ? singleLetterBadgeWidth : doubleLetterBadgeWidth
            let size = CGSize(width: width, height: badgeHeight)
            let firstRect = group.rects[0]
            let desired = clampOrigin(
                CGPoint(x: firstRect.minX - 3, y: firstRect.minY - 3),
                size: size,
                viewport: visible
            )
            let chosen =
                collisionFreeOrigin(
                    desired: desired,
                    size: size,
                    viewport: visible,
                    placed: placed
                ) ?? desired
            let badge = CGRect(origin: chosen, size: size)
            let moved = hypot(chosen.x - desired.x, chosen.y - desired.y) > 5
            placed.append(badge)
            hints.append(
                HighlightsLinkHint(
                    id: group.id,
                    pageIndex: group.pageIndex,
                    target: group.target,
                    code: code,
                    highlightRects: group.rects,
                    badgeFrame: badge,
                    anchorPoint: desired,
                    needsLeaderTick: moved,
                    linkText: group.linkText
                )
            )
        }
        return HighlightsLinkHintsLayout(
            hints: hints, totalEligible: total, overflowCount: overflow)
    }

    private struct Group {
        let id: String
        let pageIndex: Int
        let target: HighlightsLinkTarget
        var rects: [CGRect]
        let linkText: String?
    }

    private static func coalesce(_ annotations: [HighlightsLinkHintAnnotation]) -> [Group] {
        var groups: [Group] = []
        for annotation in annotations {
            if let lastIndex = groups.indices.last,
                canMerge(annotation, into: groups[lastIndex])
            {
                groups[lastIndex].rects.append(annotation.rect)
                continue
            }
            groups.append(
                Group(
                    id: annotation.id,
                    pageIndex: annotation.pageIndex,
                    target: annotation.target,
                    rects: [annotation.rect],
                    linkText: annotation.linkText
                )
            )
        }
        return groups
    }

    private static func canMerge(_ annotation: HighlightsLinkHintAnnotation, into group: Group)
        -> Bool
    {
        guard annotation.pageIndex == group.pageIndex, annotation.target == group.target,
            let previous = group.rects.last
        else {
            return false
        }
        let verticalGap = annotation.rect.minY - previous.maxY
        return verticalGap >= -2 && verticalGap <= 14 && annotation.rect.minX < previous.midX
    }

    private static func readingOrder(
        _ lhs: HighlightsLinkHintAnnotation,
        _ rhs: HighlightsLinkHintAnnotation
    ) -> Bool {
        if lhs.pageIndex != rhs.pageIndex { return lhs.pageIndex < rhs.pageIndex }
        let leftRow = floor(lhs.rect.minY / 8)
        let rightRow = floor(rhs.rect.minY / 8)
        if leftRow != rightRow { return leftRow < rightRow }
        if lhs.rect.minX != rhs.rect.minX { return lhs.rect.minX < rhs.rect.minX }
        if lhs.rect.minY != rhs.rect.minY { return lhs.rect.minY < rhs.rect.minY }
        return lhs.id < rhs.id
    }

    private static func collisionFreeOrigin(
        desired: CGPoint,
        size: CGSize,
        viewport: CGRect,
        placed: [CGRect]
    ) -> CGPoint? {
        if !collides(CGRect(origin: desired, size: size), with: placed) { return desired }
        let stepX = size.width + collisionGap
        let stepY = size.height + collisionGap
        let maxRing = max(
            1,
            Int(ceil(max(viewport.width / stepX, viewport.height / stepY)))
        )
        for ring in 1...maxRing {
            var offsets: [(Int, Int)] = []
            for x in -ring...ring {
                offsets.append((x, -ring))
                offsets.append((x, ring))
            }
            if ring > 1 {
                for y in (-ring + 1)..<ring {
                    offsets.append((-ring, y))
                    offsets.append((ring, y))
                }
            } else {
                offsets.append((-ring, 0))
                offsets.append((ring, 0))
            }
            offsets.sort { lhs, rhs in
                let lhsDistance = pow(CGFloat(lhs.0) * stepX, 2) + pow(CGFloat(lhs.1) * stepY, 2)
                let rhsDistance = pow(CGFloat(rhs.0) * stepX, 2) + pow(CGFloat(rhs.1) * stepY, 2)
                if lhsDistance != rhsDistance { return lhsDistance < rhsDistance }
                if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
                return lhs.0 < rhs.0
            }
            for (x, y) in offsets {
                let origin = clampOrigin(
                    CGPoint(x: desired.x + CGFloat(x) * stepX, y: desired.y + CGFloat(y) * stepY),
                    size: size,
                    viewport: viewport
                )
                let candidate = CGRect(origin: origin, size: size)
                if !collides(candidate, with: placed) { return origin }
            }
        }
        return nil
    }

    private static func collides(_ candidate: CGRect, with placed: [CGRect]) -> Bool {
        let expanded = candidate.insetBy(dx: -collisionGap / 2, dy: -collisionGap / 2)
        return placed.contains { existing in
            expanded.intersects(existing.insetBy(dx: -collisionGap / 2, dy: -collisionGap / 2))
        }
    }

    private static func clampOrigin(_ origin: CGPoint, size: CGSize, viewport: CGRect) -> CGPoint {
        let minX = viewport.minX + viewportMargin
        let minY = viewport.minY + viewportMargin
        let maxX = max(minX, viewport.maxX - viewportMargin - size.width)
        let maxY = max(minY, viewport.maxY - viewportMargin - size.height)
        return CGPoint(x: min(max(origin.x, minX), maxX), y: min(max(origin.y, minY), maxY))
    }

    private static func clipped(
        _ rect: CGRect,
        to viewport: CGRect,
        minimumWidth: CGFloat,
        minimumHeight: CGFloat
    ) -> CGRect? {
        guard isUsable(rect), rect.width > 0, rect.height > 0 else { return nil }
        let intersection = rect.intersection(viewport)
        guard !intersection.isNull,
            intersection.width >= minimumWidth, intersection.height >= minimumHeight
        else {
            return nil
        }
        return intersection
    }

    private static func isUsable(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite
            && rect.origin.x.isFinite && rect.origin.y.isFinite
            && rect.width.isFinite && rect.height.isFinite
    }

    private static func rotatedPoint(
        _ point: CGPoint,
        rotation: Int,
        cropWidth: CGFloat,
        cropHeight: CGFloat
    ) -> CGPoint {
        switch rotation {
        case 90: return CGPoint(x: point.y, y: cropWidth - point.x)
        case 180: return CGPoint(x: cropWidth - point.x, y: cropHeight - point.y)
        case 270: return CGPoint(x: cropHeight - point.y, y: point.x)
        default: return point
        }
    }
}

public enum HighlightsLinkHintsSessionAction: Equatable, Sendable {
    case hintCharacter(Character)
    case backspace
    case tab
    case returnKey
    case escape
    case q
    case controlBracket
}

public enum HighlightsLinkHintsSessionResult: Equatable, Sendable {
    case prefixMatched
    case noMatch
    case modeChanged
    case dispatch(HighlightsLinkHint)
    case dismiss
    case unchanged
}

/// Pure session state for the overlay. The captured annotations never change;
/// mode flips derive a fresh eligible layout from the same snapshot.
public struct HighlightsLinkHintsSession: Equatable, Sendable {
    public let allVisibleTargets: [HighlightsLinkHintAnnotation]
    public let viewport: CGRect
    public private(set) var mode: HighlightsLinkHintMode
    public private(set) var activeHints: [HighlightsLinkHint]
    public private(set) var prefix: String
    public private(set) var feedback: String?
    public private(set) var totalEligible: Int
    public private(set) var overflowCount: Int

    public init(
        allVisibleTargets: [HighlightsLinkHintAnnotation],
        viewport: CGRect,
        mode: HighlightsLinkHintMode = .foreground
    ) {
        self.allVisibleTargets = allVisibleTargets
        self.viewport = viewport
        self.mode = mode
        prefix = ""
        feedback = nil
        let layout = HighlightsLinkHintsGeometry.layout(
            annotations: allVisibleTargets,
            viewport: viewport,
            mode: mode
        )
        activeHints = layout.hints
        totalEligible = layout.totalEligible
        overflowCount = layout.overflowCount
    }

    public var destinationPreview: String? {
        guard let candidate = matchingHints.first, matchingHints.count == 1 else { return nil }
        return HighlightsLinkHintsDisplay.destinationPreview(for: candidate.target)
    }

    /// Hints still reachable with the typed prefix. Badge letters stay fixed.
    public var matchingHints: [HighlightsLinkHint] {
        guard !prefix.isEmpty else { return activeHints }
        return activeHints.filter { $0.code.hasPrefix(prefix) }
    }

    public mutating func clearFeedback() {
        feedback = nil
    }

    /// Mode capsule content, without view-specific iconography.
    public var modeCapsuleCopy: String {
        if overflowCount > 0 { return "Showing first 196 links · zoom in" }
        if activeHints.isEmpty {
            if mode == .backgroundTab, totalForegroundLinks > 0 {
                return "No web links visible · press f for \(totalForegroundLinks) internal links"
            }
            return "No links visible"
        }
        if let feedback { return feedback }
        switch mode {
        case .foreground:
            return "Open link · \(matchingHints.count) links · ⇥ bg · esc"
        case .backgroundTab:
            return "Background tab · \(matchingHints.count) web links · ⇥ fg · esc"
        }
    }

    @discardableResult
    public mutating func handle(_ action: HighlightsLinkHintsSessionAction)
        -> HighlightsLinkHintsSessionResult
    {
        switch action {
        case .escape, .q, .controlBracket:
            return .dismiss
        case .tab:
            mode = mode == .foreground ? .backgroundTab : .foreground
            prefix = ""
            feedback = nil
            refreshLayout()
            return .modeChanged
        case .backspace:
            guard !prefix.isEmpty else { return .unchanged }
            prefix.removeLast()
            feedback = nil
            return .prefixMatched
        case .returnKey:
            let matches = matchingHints
            guard matches.count == 1, let selected = matches.first else { return .unchanged }
            return .dispatch(selected)
        case .hintCharacter(let character):
            let normalized = String(character).uppercased()
            guard normalized.count == 1,
                let letter = normalized.first,
                HighlightsLinkHintsGeometry.alphabet.contains(String(letter))
            else {
                return noMatch()
            }
            let proposed = prefix + String(letter)
            let matches = activeHints.filter { $0.code.hasPrefix(proposed) }
            guard !matches.isEmpty else { return noMatch() }
            prefix = proposed
            feedback = nil
            if matches.count == 1, matches[0].code == prefix {
                return .dispatch(matches[0])
            }
            return .prefixMatched
        }
    }

    private var totalForegroundLinks: Int {
        HighlightsLinkHintsGeometry.layout(
            annotations: allVisibleTargets,
            viewport: viewport,
            mode: .foreground
        ).totalEligible
    }

    private mutating func noMatch() -> HighlightsLinkHintsSessionResult {
        feedback = "No match · ⌫ reset"
        return .noMatch
    }

    private mutating func refreshLayout() {
        let layout = HighlightsLinkHintsGeometry.layout(
            annotations: allVisibleTargets,
            viewport: viewport,
            mode: mode
        )
        activeHints = layout.hints
        totalEligible = layout.totalEligible
        overflowCount = layout.overflowCount
    }
}

public struct HighlightsBackgroundTabToast: Equatable, Sendable {
    public let title: String
    public let destination: String
    public let detail: String?
    public let burstCount: Int

    public init(title: String, destination: String, detail: String?, burstCount: Int) {
        self.title = title
        self.destination = destination
        self.detail = detail
        self.burstCount = burstCount
    }
}

/// Deterministic rolling burst counter. Pass the caller's clock reading as
/// `now`; tests can inject a fixed or advancing clock without sleeping.
public struct HighlightsBackgroundTabToastTracker: Equatable, Sendable {
    public static let burstWindow: TimeInterval = 15
    private var successfulOpens: [Date] = []

    public init() {}

    public mutating func record(
        url: URL,
        linkText: String? = nil,
        now: Date = Date()
    ) -> HighlightsBackgroundTabToast {
        successfulOpens = successfulOpens.filter { timestamp in
            let age = now.timeIntervalSince(timestamp)
            return age >= 0 && age <= Self.burstWindow
        }
        successfulOpens.append(now)
        let count = successfulOpens.count
        return HighlightsBackgroundTabToast(
            title: count == 1 ? "Opened in background" : "Opened in background · \(count)",
            destination: HighlightsLinkHintsDisplay.cleanWebDestination(url),
            detail: HighlightsLinkHintsDisplay.cleanLinkText(linkText),
            burstCount: count
        )
    }
}

public enum HighlightsLinkHintsDisplay {
    public static func cleanWebDestination(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.host ?? url.absoluteString
        }
        components.user = nil
        components.password = nil
        components.query = nil
        components.fragment = nil
        let host = components.host ?? ""
        let path = components.path
        return path.isEmpty || path == "/" ? host : host + path
    }

    public static func cleanLinkText(_ text: String?) -> String? {
        guard let text else { return nil }
        let cleaned =
            text
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        guard !cleaned.isEmpty, cleaned.count <= 80,
            !cleaned.unicodeScalars.contains(where: isControlScalar)
        else {
            return nil
        }
        return cleaned
    }

    public static func destinationPreview(for target: HighlightsLinkTarget) -> String {
        switch target {
        case .web(let url), .externalApp(let url):
            return cleanWebDestination(url)
        case .internalGoTo(let pageIndex, _):
            return "→ Page \(pageIndex + 1)"
        case .remotePDF(let filePath, let pageIndex):
            let name = URL(fileURLWithPath: filePath).lastPathComponent
            if let pageIndex { return "\(name) · Page \(pageIndex + 1)" }
            return name
        }
    }
}

private enum HighlightsLinkHintsURL {
    static func validated(_ raw: String) -> URL? {
        guard !raw.isEmpty,
            raw == raw.trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.unicodeScalars.contains(where: isControlScalar),
            !raw.contains(where: \.isWhitespace),
            let components = URLComponents(string: raw),
            let scheme = components.scheme?.lowercased(),
            ["http", "https", "obsidian", "mailto", "tel", "highlights"].contains(scheme),
            components.user == nil, components.password == nil,
            let url = components.url
        else {
            return nil
        }

        if scheme == "http" || scheme == "https" {
            guard let host = components.host, !host.isEmpty,
                host == host.trimmingCharacters(in: .whitespacesAndNewlines),
                !host.contains(where: { "/?#@%".contains($0) }),
                !host.unicodeScalars.contains(where: isControlScalar)
            else {
                return nil
            }
        } else if components.path.isEmpty && components.host == nil {
            return nil
        }
        return url
    }
}

private func isControlScalar(_ scalar: UnicodeScalar) -> Bool {
    scalar.value <= 0x1F || scalar.value == 0x7F
}
