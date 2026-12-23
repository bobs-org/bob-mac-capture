import XCTest

@testable import CaptureCore

final class SnipstopEnvironmentTests: XCTestCase {
    private let bare = ["LANG": "fr_FR.UTF-8", "PATH": "/usr/bin:/bin"]

    func testALoginLaunchStillFindsChezmoiGitAndSSH() {
        let environment = SnipstopEnvironmentBuilder(
            homeDirectory: "/Users/me", currentEnvironment: bare, systemPathEntries: ["/extra"]
        ).build()
        XCTAssertEqual(Set(environment.keys), ["HOME", "LANG", "LC_CTYPE", "PATH"])
        XCTAssertEqual(environment["HOME"], "/Users/me")
        XCTAssertEqual(environment["LANG"], "fr_FR.UTF-8")
        XCTAssertEqual(
            environment["PATH"],
            BobEnvironmentBuilder(
                homeDirectory: "/Users/me", currentEnvironment: bare, systemPathEntries: ["/extra"]
            ).build()["PATH"])
        XCTAssertEqual(environment["PATH"]?.contains("/opt/homebrew/bin"), true)
    }

    func testOnlyTheCatalogPathsAndTheSSHAgentPassThrough() {
        let passed = [
            "SNIPSTOP_CONFIG": "/c/snippets.yml", "SSH_AUTH_SOCK": "/s", "XDG_CONFIG_HOME": "/x",
        ]
        let current = bare.merging(passed) { $1 }.merging([
            "BOB_DIR": "/vault", "GIT_DIR": "/elsewhere", "NO_COLOR": "1",
        ]) { $1 }
        let environment = SnipstopEnvironmentBuilder(
            homeDirectory: "/Users/me", currentEnvironment: current, systemPathEntries: []
        ).build()
        for (key, value) in passed {
            XCTAssertEqual(environment[key], value)
        }
        for key in ["BOB_DIR", "GIT_DIR", "NO_COLOR"] {
            XCTAssertNil(environment[key], key)
        }
        let blank = SnipstopEnvironmentBuilder(
            homeDirectory: "/Users/me", currentEnvironment: ["SNIPSTOP_CONFIG": ""],
            systemPathEntries: []
        ).build()
        XCTAssertNil(blank["SNIPSTOP_CONFIG"])
    }
}
