import Foundation

/// Where the version goes in the capture panel's title bar, in points from the panel's
/// left edge. The capacity never moves: it ends `trailingInset` before the right edge.
public struct CapturePanelTitlePlacement: Equatable, Sendable {
    /// Kept clear for the window buttons.
    public static let leadingClearance = 80.0
    /// Kept between the version and the capacity.
    public static let capacityGap = 12.0

    public let titleX: Double
    /// Less than the version's own width when it has to be shortened.
    public let titleWidth: Double

    public var titleMaxX: Double {
        titleX + titleWidth
    }

    /// Centers the version, shifts it left when the capacity is in the way, and shortens
    /// it when it would then reach the window buttons. `capacityWidth` is nil without a
    /// capacity.
    public init(
        panelWidth: Double, titleWidth: Double, capacityWidth: Double?, trailingInset: Double
    ) {
        var end = panelWidth - trailingInset
        if let capacityWidth {
            end -= capacityWidth + Self.capacityGap
        }
        let centered = (panelWidth - titleWidth) / 2
        titleX = max(Self.leadingClearance, min(centered, end - titleWidth))
        self.titleWidth = max(0, min(titleWidth, end - titleX))
    }
}
