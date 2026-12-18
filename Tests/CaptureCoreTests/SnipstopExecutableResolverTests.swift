import Foundation
import XCTest

@testable import CaptureCore

final class SnipstopExecutableResolverTests: XCTestCase {
    private var tempDirectory: URL!

    override func setUpWithError() throws {
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    func testRejectsRelativeOverride() {
        let resolver = SnipstopExecutableResolver(
            homeDirectory: tempDirectory, candidates: [])

        XCTAssertThrowsError(
            try resolver.resolve(configuredOverride: "bin/snipstop")
        ) { error in
            XCTAssertEqual(
                error as? SnipstopResolverError,
                .executableOverrideNotAbsolute("bin/snipstop")
            )
        }
    }

    func testRejectsNonExecutableOverrideWithoutFallingThrough() throws {
        let missing = tempDirectory.appendingPathComponent("missing-snipstop").path
        let candidate = try makeExecutable(named: "snipstop").path
        let resolver = SnipstopExecutableResolver(
            homeDirectory: tempDirectory, candidates: [candidate])

        XCTAssertThrowsError(try resolver.resolve(configuredOverride: missing)) {
            error in
            XCTAssertEqual(
                error as? SnipstopResolverError,
                .executableNotRunnable(missing)
            )
        }
    }

    func testUsesExecutableOverrideBeforeCandidates() throws {
        let override = try makeExecutable(named: "override-snipstop")
        let candidate = try makeExecutable(named: "candidate-snipstop")
        let resolver = SnipstopExecutableResolver(
            homeDirectory: tempDirectory, candidates: [candidate.path])

        XCTAssertEqual(
            try resolver.resolve(configuredOverride: override.path), override.path)
    }

    func testFallsThroughGuiSafeCandidates() throws {
        let candidate = try makeExecutable(named: "snipstop")
        let resolver = SnipstopExecutableResolver(
            homeDirectory: tempDirectory,
            candidates: [tempDirectory.appendingPathComponent("missing").path, candidate.path]
        )

        XCTAssertEqual(try resolver.resolve(configuredOverride: nil), candidate.path)
    }

    func testThrowsNotFoundWhenNoCandidateIsExecutable() {
        let resolver = SnipstopExecutableResolver(
            homeDirectory: tempDirectory,
            candidates: [tempDirectory.appendingPathComponent("missing").path])

        XCTAssertThrowsError(try resolver.resolve(configuredOverride: nil)) { error in
            XCTAssertEqual(
                error as? SnipstopResolverError,
                .executableNotFound([tempDirectory.appendingPathComponent("missing").path]))
        }
    }

    func testDefaultCandidatesProbeCargoBinFirst() {
        let candidates = SnipstopExecutableResolver.defaultCandidates(
            homeDirectory: tempDirectory)
        XCTAssertEqual(
            candidates,
            [
                "\(tempDirectory.path)/.cargo/bin/snipstop",
                "\(tempDirectory.path)/bin/snipstop",
                "/opt/homebrew/bin/snipstop",
                "/usr/local/bin/snipstop",
            ])
    }

    func testConfigResolverPrefersEnvVarOverXdgOverDefault() {
        let envResolver = SnipstopConfigPathResolver(
            environment: [
                "SNIPSTOP_CONFIG": "/tmp/env_snippets.yml",
                "XDG_CONFIG_HOME": "/tmp/xdg",
            ],
            homeDirectory: tempDirectory)
        XCTAssertEqual(
            envResolver.resolve().path, "/tmp/env_snippets.yml")

        let xdgResolver = SnipstopConfigPathResolver(
            environment: ["XDG_CONFIG_HOME": "/tmp/xdg"],
            homeDirectory: tempDirectory)
        XCTAssertEqual(
            xdgResolver.resolve().path, "/tmp/xdg/snipstop/snippets.yml")

        let defaultResolver = SnipstopConfigPathResolver(
            environment: [:], homeDirectory: tempDirectory)
        XCTAssertEqual(
            defaultResolver.resolve().path,
            tempDirectory.appendingPathComponent(".config/snipstop/snippets.yml").path)
    }

    func testConfigResolverExpandsTilde() {
        let resolver = SnipstopConfigPathResolver(
            environment: ["SNIPSTOP_CONFIG": "~/env_snippets.yml"],
            homeDirectory: tempDirectory)
        XCTAssertEqual(
            resolver.resolve().path,
            tempDirectory.appendingPathComponent("env_snippets.yml").path)
    }

    func testConfigResolverParentAndDeepestExistingDirectory() throws {
        let nested = tempDirectory.appendingPathComponent("a/b", isDirectory: true)
        try FileManager.default.createDirectory(
            at: nested, withIntermediateDirectories: true)
        let configURL = nested.appendingPathComponent("snipstop/snippets.yml")
        let resolver = SnipstopConfigPathResolver(
            environment: [:], homeDirectory: tempDirectory)

        let snipstopDir = nested.appendingPathComponent("snipstop", isDirectory: true)
        XCTAssertEqual(
            resolver.parentDirectoryURL(for: configURL).path, snipstopDir.path)
        // `snipstop/` does not exist yet, so the watcher roots at `b/`.
        XCTAssertEqual(
            resolver.deepestExistingDirectory(for: configURL).path, nested.path)
        XCTAssertFalse(resolver.configExists(at: configURL))

        let created = nested.appendingPathComponent("snipstop", isDirectory: true)
        try FileManager.default.createDirectory(at: created, withIntermediateDirectories: true)
        XCTAssertEqual(
            resolver.deepestExistingDirectory(for: configURL).path, created.path)
    }

    private func makeExecutable(named name: String) throws -> URL {
        let url = tempDirectory.appendingPathComponent(name)
        try "#!/bin/sh\nexit 0\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }
}
