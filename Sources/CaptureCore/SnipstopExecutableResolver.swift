import Foundation

/// Typed resolver failure for the `snipstop` executable.
public enum SnipstopResolverError: Error, Equatable, CustomStringConvertible {
    case executableOverrideNotAbsolute(String)
    case executableNotFound([String])
    case executableNotRunnable(String)

    public var description: String {
        switch self {
        case .executableOverrideNotAbsolute(let path):
            return "Configured snipstop executable must be an absolute path: \(path)"
        case .executableNotFound(let candidates):
            return
                "Unable to find an executable snipstop. Checked: \(candidates.joined(separator: ", "))"
        case .executableNotRunnable(let path):
            return "Configured snipstop executable is not executable: \(path)"
        }
    }
}

/// Resolves the `snipstop` executable without ever spawning a login shell.
public struct SnipstopExecutableResolver: Sendable {
    public let fileManager: FileManager
    public let homeDirectory: URL
    public let candidates: [String]

    public init(
        fileManager: FileManager = .default,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        candidates: [String]? = nil
    ) {
        self.fileManager = fileManager
        self.homeDirectory = homeDirectory
        self.candidates = candidates ?? Self.defaultCandidates(homeDirectory: homeDirectory)
    }

    public func resolve(configuredOverride: String?) throws -> String {
        if let configuredOverride,
            !configuredOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            guard configuredOverride.hasPrefix("/") else {
                throw SnipstopResolverError.executableOverrideNotAbsolute(configuredOverride)
            }
            guard fileManager.isExecutableFile(atPath: configuredOverride) else {
                throw SnipstopResolverError.executableNotRunnable(configuredOverride)
            }
            return configuredOverride
        }

        for candidate in candidates where fileManager.isExecutableFile(atPath: candidate) {
            return candidate
        }

        throw SnipstopResolverError.executableNotFound(candidates)
    }

    public static func defaultCandidates(homeDirectory: URL) -> [String] {
        let home = homeDirectory.path
        return [
            "\(home)/.cargo/bin/snipstop",
            "\(home)/bin/snipstop",
            "/opt/homebrew/bin/snipstop",
            "/usr/local/bin/snipstop",
        ]
    }
}

/// Resolves the active `snippets.yml` path, matching `snipstop-core` precedence:
/// `SNIPSTOP_CONFIG` then `XDG_CONFIG_HOME/snipstop/snippets.yml` then
/// `~/.config/snipstop/snippets.yml`.
public struct SnipstopConfigPathResolver: Sendable {
    public let fileManager: FileManager
    public let environment: [String: String]
    public let homeDirectory: URL

    public init(
        fileManager: FileManager = .default,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.fileManager = fileManager
        self.environment = environment
        self.homeDirectory = homeDirectory
    }

    /// Resolves the config path. An explicit override wins over the environment.
    public func resolve(configFileOverride: String? = nil) -> URL {
        if let configFileOverride,
            !configFileOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return expandTilde(configFileOverride)
        }
        if let configured = environment["SNIPSTOP_CONFIG"],
            !configured.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return expandTilde(configured)
        }
        if let xdg = environment["XDG_CONFIG_HOME"],
            !xdg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return expandTilde(xdg).appendingPathComponent("snipstop/snippets.yml")
        }
        return homeDirectory.appendingPathComponent(".config/snipstop/snippets.yml")
    }

    /// The directory that owns the config file, for watcher setup.
    public func parentDirectoryURL(for configURL: URL) -> URL {
        configURL.deletingLastPathComponent()
    }

    /// The deepest existing ancestor of the config file. The watcher roots
    /// there and re-roots when `snipstop/` is created.
    public func deepestExistingDirectory(for configURL: URL) -> URL {
        var candidate = parentDirectoryURL(for: configURL)
        while true {
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: candidate.path, isDirectory: &isDirectory),
                isDirectory.boolValue
            {
                return candidate
            }
            let parent = candidate.deletingLastPathComponent()
            if parent == candidate {
                return candidate
            }
            candidate = parent
        }
    }

    public func configExists(at configURL: URL) -> Bool {
        fileManager.fileExists(atPath: configURL.path)
    }

    private func expandTilde(_ path: String) -> URL {
        if path == "~" {
            return homeDirectory
        }
        if path.hasPrefix("~/") {
            return homeDirectory.appendingPathComponent(String(path.dropFirst(2)))
        }
        return URL(fileURLWithPath: path)
    }
}
