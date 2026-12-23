import Foundation

/// Builds the environment every `snipstop` run gets, exports and writes alike, so that
/// they always see the same catalog.
///
/// An app opened at login has a bare `PATH`, but a save needs `chezmoi`, `git`, and `ssh`.
/// This uses the search path `bob` gets, and passes on only what finds the catalog and
/// the SSH agent.
public struct SnipstopEnvironmentBuilder: Sendable {
    public static let preservedKeys = ["SNIPSTOP_CONFIG", "SSH_AUTH_SOCK", "XDG_CONFIG_HOME"]
    private static let localeKeys: Set<String> = ["LANG", "LC_ALL", "LC_CTYPE"]

    private let currentEnvironment: [String: String]
    private let base: BobEnvironmentBuilder

    public init(
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        currentEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        systemPathEntries: [String]? = nil
    ) {
        self.currentEnvironment = currentEnvironment
        base = BobEnvironmentBuilder(
            homeDirectory: homeDirectory,
            currentEnvironment: currentEnvironment.filter { Self.localeKeys.contains($0.key) },
            systemPathEntries: systemPathEntries
        )
    }

    public func build() -> [String: String] {
        var environment = base.build()
        for key in Self.preservedKeys {
            if let value = currentEnvironment[key], !value.isEmpty {
                environment[key] = value
            }
        }
        return environment
    }
}
