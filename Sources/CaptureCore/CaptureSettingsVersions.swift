import Foundation

/// Settings › Bob version rows and the Copy Versions pasteboard payload.
/// Pure so Linux tests cover every state without AppKit.
public enum CaptureSettingsVersions {
    /// Visible Settings value for one title half: a stamped version,
    /// `Checking…`, `Unknown`, or `Not resolved`.
    public static func rowText(for half: CapturePanelTitlePresentation.Half) -> String {
        switch half.state {
        case .pending:
            return "Checking…"
        case .unknown:
            return "Unknown"
        case .notFound:
            return "Not resolved"
        case .known:
            return half.fullText
        }
    }

    /// Copy-payload token for one half. Known versions keep their display
    /// string; honest failures stay lowercase so a paste matches the title
    /// words: `unknown`, `not resolved`, or `checking`.
    public static func copyToken(for half: CapturePanelTitlePresentation.Half) -> String {
        switch half.state {
        case .pending:
            return "checking"
        case .unknown:
            return "unknown"
        case .notFound:
            return "not resolved"
        case .known:
            return half.fullText
        }
    }

    /// Shorten `path` when it is under `homeDirectory`: `/Users/x/.cargo/bin/bob`
    /// becomes `~/.cargo/bin/bob`. Other paths stay absolute.
    public static func abbreviatedPath(_ path: String, homeDirectory: String) -> String {
        let home =
            homeDirectory.hasSuffix("/")
            ? String(homeDirectory.dropLast()) : homeDirectory
        guard !home.isEmpty else {
            return path
        }
        if path == home {
            return "~"
        }
        guard path.hasPrefix(home + "/") else {
            return path
        }
        return "~" + path.dropFirst(home.count)
    }

    /// The Copy Versions payload. Omits the `bob:` line when the executable
    /// is not resolved. Never includes the vault path or the environment.
    public static func copyText(
        cli: CapturePanelTitlePresentation.Half,
        app: CapturePanelTitlePresentation.Half,
        resolvedPath: String?,
        homeDirectory: String
    ) -> String {
        var lines = [
            "bob-cli \(copyToken(for: cli))",
            "bob-mac-capture \(copyToken(for: app))",
        ]
        if cli.state != .notFound,
            let resolvedPath,
            !resolvedPath.isEmpty
        {
            lines.append(
                "bob: \(abbreviatedPath(resolvedPath, homeDirectory: homeDirectory))"
            )
        }
        return lines.joined(separator: "\n")
    }
}
