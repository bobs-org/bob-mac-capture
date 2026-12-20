import Foundation

public enum SaseResolverError: Error, Equatable, LocalizedError {
    case executableOverrideNotAbsolute(String)
    case executableNotRunnable(String)
    case executableNotFound([String])

    public var errorDescription: String? {
        switch self {
        case .executableOverrideNotAbsolute(let path):
            return "Configured sase executable must be an absolute path: \(path)"
        case .executableNotRunnable(let path):
            return "Configured sase executable is not executable: \(path)"
        case .executableNotFound(let paths):
            return "Unable to find sase. Checked: \(paths.joined(separator: ", "))"
        }
    }
}

/// GUI launches have no reliable shell environment. Never consult PATH.
public struct SaseExecutableResolver: Sendable {
    public let candidates: [String]

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        candidates = [
            homeDirectory.appendingPathComponent(".local/bin/sase").path,
            homeDirectory.appendingPathComponent(".cargo/bin/sase").path,
            "/opt/homebrew/bin/sase",
            "/usr/local/bin/sase",
        ]
    }

    public func resolve(configuredOverride: String? = nil) throws -> String {
        func runnable(_ path: String) -> Bool {
            var directory: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &directory)
                && !directory.boolValue && FileManager.default.isExecutableFile(atPath: path)
        }

        if let path = configuredOverride, !path.trimmingCharacters(in: .whitespaces).isEmpty {
            guard path.hasPrefix("/") else {
                throw SaseResolverError.executableOverrideNotAbsolute(path)
            }
            guard runnable(path) else { throw SaseResolverError.executableNotRunnable(path) }
            return path
        }
        guard let path = candidates.first(where: runnable) else {
            throw SaseResolverError.executableNotFound(candidates)
        }
        return path
    }
}
