import Foundation

public struct BobEnvironmentBuilder: Sendable {
    public var homeDirectory: String
    public var bobDirectory: String?
    public var currentEnvironment: [String: String]
    private var registeredSystemPathEntries: [String]

    public init(
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        bobDirectory: String? = nil,
        currentEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        systemPathEntries: [String]? = nil
    ) {
        self.homeDirectory = homeDirectory
        self.bobDirectory = bobDirectory
        self.currentEnvironment = currentEnvironment
        self.registeredSystemPathEntries = systemPathEntries ?? Self.systemPathEntries()
    }

    public func build() -> [String: String] {
        var pathEntries = [
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(homeDirectory)/.local/bin",
            "\(homeDirectory)/.cargo/bin",
            "\(homeDirectory)/bin",
        ]
        var seenPathEntries = Set(pathEntries)
        for entry in registeredSystemPathEntries where seenPathEntries.insert(entry).inserted {
            pathEntries.append(entry)
        }

        var environment: [String: String] = [
            "HOME": homeDirectory,
            "PATH": pathEntries.joined(separator: ":"),
            "LANG": currentEnvironment["LANG"] ?? "en_US.UTF-8",
            "LC_CTYPE": currentEnvironment["LC_CTYPE"] ?? "UTF-8",
        ]

        if let lcAll = currentEnvironment["LC_ALL"], !lcAll.isEmpty {
            environment["LC_ALL"] = lcAll
        }

        if let bobDirectory, !bobDirectory.isEmpty {
            environment["BOB_DIR"] = bobDirectory
        }

        for key in Self.preservedOverrideKeys {
            if key == "BOB_DIR", bobDirectory != nil {
                continue
            }
            if let value = currentEnvironment[key], !value.isEmpty {
                environment[key] = value
            }
        }

        return environment
    }

    public static func systemPathEntries(
        etcDirectory: URL = URL(fileURLWithPath: "/etc"),
        fileManager: FileManager = .default
    ) -> [String] {
        let pathsFile = etcDirectory.appendingPathComponent("paths", isDirectory: false)
        let pathsDirectory = etcDirectory.appendingPathComponent("paths.d", isDirectory: true)
        let pathFiles: [URL] = (try? fileManager.contentsOfDirectory(
            at: pathsDirectory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: []
        ))?
            .filter { file in
                guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey]) else {
                    return false
                }
                return values.isRegularFile == true
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []

        return ([pathsFile] + pathFiles).flatMap { file -> [String] in
            guard let contents = try? String(contentsOf: file, encoding: .utf8) else {
                return []
            }
            return contents
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0.hasPrefix("/") }
        }
    }

    public static let preservedOverrideKeys: Set<String> = [
        "BOB_CAPTURE_DEBUG",
        "BOB_CAPTURE_TEMPLATES_FILE",
        "BOB_CONFIG_FILE",
        "BOB_DIR",
        "BOB_LOG",
        "BOB_LOG_LEVEL",
        "BOB_NO_COLOR",
        "NO_COLOR",
        "RUST_LOG",
        "XDG_STATE_HOME",
    ]
}
