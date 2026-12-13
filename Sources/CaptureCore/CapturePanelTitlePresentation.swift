import Foundation

/// Value type for the capture-panel title: the bullet-b glyph plus the bob-cli
/// and Mac Capture builds, each with its own state, warning token, and
/// updated flag.
///
/// Title: `CLI 0.8.0+130.g9b60a31 · APP 0.1.0+926.gca8f86`. The wordmark is
/// gone; each half is labelled. The warning rule lives here so it is testable
/// without a Mac: anything that does not name one clean commit — dirty,
/// unstamped, unknown, not found — renders in the warning color.
public struct CapturePanelTitlePresentation: Equatable, Sendable {
    public enum HalfState: Equatable, Sendable {
        /// The first read is still running. Shows an ellipsis, never a spinner.
        case pending
        /// A version string is known.
        case known
        /// The read failed or was unreadable.
        case unknown
        /// The executable is not resolved (the bob half only).
        case notFound
    }

    public enum Glyph: Equatable, Sendable {
        case ready
        case unresolved
    }

    /// One side of the title: `CLI …` or `APP …`.
    public struct Half: Equatable, Sendable {
        /// Visible label: `CLI` or `APP`.
        public let label: String
        /// Spoken label: `CLI` or `App`.
        public let spokenLabel: String
        public let state: HalfState
        /// Raw display string when known, e.g. `0.8.0+130.g9b60a31.dirty`.
        public let version: String?
        public let updated: Bool

        public init(
            label: String,
            spokenLabel: String,
            state: HalfState,
            version: String?,
            updated: Bool
        ) {
            self.label = label
            self.spokenLabel = spokenLabel
            self.state = state
            self.version = version
            self.updated = updated
        }

        public var display: DisplayVersion? {
            guard state == .known, let version else {
                return nil
            }
            return DisplayVersion.parse(version)
        }

        /// Full visible version text when known, else the state word:
        /// `0.8.0+130.g9b60a31.dirty`, `0.8.0`, `…`, `unknown`, `not found`.
        public var fullText: String {
            switch state {
            case .pending:
                return "…"
            case .unknown:
                return "unknown"
            case .notFound:
                return "not found"
            case .known:
                guard let display else {
                    return version ?? "unknown"
                }
                return display.mainText + (display.warningToken ?? "")
            }
        }

        /// `fullText` with the commit count dropped for narrow space. The SHA
        /// is never dropped; state words are unchanged.
        public var compactText: String {
            switch state {
            case .pending, .unknown, .notFound:
                return fullText
            case .known:
                guard let display else {
                    return version ?? "unknown"
                }
                return display.compactMainText + (display.warningToken ?? "")
            }
        }

        /// The trailing warning token when only part of the text warns
        /// (`.dirty`, `+unstamped`), else nil. `unknown` and `not found`
        /// warn as a whole; see `warnsWholeText`.
        public var warningToken: String? {
            guard state == .known else {
                return nil
            }
            return display?.warningToken
        }

        /// The main text without the warning token, for two-color rendering.
        public var mainText: String {
            guard state == .known, let display else {
                return fullText
            }
            return display.mainText
        }

        /// `mainText` with the commit count dropped for narrow space. The SHA
        /// is never dropped.
        public var compactMainText: String {
            guard state == .known, let display else {
                return fullText
            }
            return display.compactMainText
        }

        /// True when the whole text renders in the warning color.
        public var warnsWholeText: Bool {
            state == .unknown || state == .notFound
        }

        /// Spoken words for this half, e.g. `CLI 0.8.0 plus 130 commits`,
        /// `CLI version unknown`, `App 0.1.0 unstamped build`. Never spells
        /// a hash.
        public var spoken: String {
            switch state {
            case .pending:
                return "\(spokenLabel) checking"
            case .unknown:
                return "\(spokenLabel) version unknown"
            case .notFound:
                return "\(spokenLabel) not found"
            case .known:
                guard let display else {
                    return "\(spokenLabel) \(version ?? "version unknown")"
                }
                return "\(spokenLabel) \(display.spoken)"
            }
        }
    }

    public let cli: Half
    public let app: Half
    public let glyph: Glyph
    public let accessibilityLabel: String
    public let windowTitle: String

    public init(cli: Half, app: Half) {
        self.cli = cli
        self.app = app
        glyph = cli.state == .notFound ? .unresolved : .ready
        let cliSpoken = cli.updated ? "\(cli.spoken), updated" : cli.spoken
        let appSpoken = app.updated ? "\(app.spoken), updated" : app.spoken
        accessibilityLabel = "Bob, \(cliSpoken); \(appSpoken)"
        windowTitle = "Bob · \(cli.label) \(cli.fullText) · \(app.label) \(app.fullText)"
    }

    public static func cliHalf(
        state: HalfState,
        version: String?,
        updated: Bool
    ) -> Half {
        Half(label: "CLI", spokenLabel: "CLI", state: state, version: version, updated: updated)
    }

    public static func appHalf(
        state: HalfState,
        version: String?,
        updated: Bool
    ) -> Half {
        Half(label: "APP", spokenLabel: "App", state: state, version: version, updated: updated)
    }
}
