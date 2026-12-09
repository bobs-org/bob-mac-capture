import Foundation

/// Value type for the capture-panel title: wordmark, optional version, emphasis,
/// glyph, accessibility label, and the plain window-title string.
public struct CapturePanelTitlePresentation: Equatable, Sendable {
    public enum Emphasis: Equatable, Sendable {
        case quiet
        case updated
    }

    public enum Glyph: Equatable, Sendable {
        case ready
        case unresolved
    }

    public let wordmark: String
    public let versionText: String?
    public let emphasis: Emphasis
    public let glyph: Glyph
    public let accessibilityLabel: String
    public let windowTitle: String

    public init(version: String?, resolved: Bool, updated: Bool) {
        wordmark = "BOB"
        glyph = resolved ? .ready : .unresolved
        let highlight = updated && resolved && version != nil
        emphasis = highlight ? .updated : .quiet
        if let version, resolved {
            versionText = "(\(version))"
            accessibilityLabel = highlight ? "Bob \(version), updated" : "Bob \(version)"
            windowTitle = "Bob \(version)"
        } else {
            versionText = nil
            if resolved {
                accessibilityLabel = "Bob, version unknown"
            } else {
                accessibilityLabel = "Bob, not resolved"
            }
            windowTitle = "Bob"
        }
    }

    public static let unresolved = CapturePanelTitlePresentation(
        version: nil,
        resolved: false,
        updated: false
    )
}
