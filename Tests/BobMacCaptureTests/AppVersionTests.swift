import Foundation
import XCTest

@testable import BobMacCapture

/// The running app's identity comes only from its own bundle: the build stamp,
/// an honest "unstamped" fallback, or nothing.
final class AppVersionTests: XCTestCase {
    private var bundleURLs: [URL] = []

    override func tearDown() {
        for url in bundleURLs {
            try? FileManager.default.removeItem(at: url)
        }
        bundleURLs = []
        super.tearDown()
    }

    private func makeBundle(info: [String: String]?) throws -> Bundle {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("app-version-\(UUID().uuidString).app")
        let contents = root.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(
            at: contents,
            withIntermediateDirectories: true
        )
        bundleURLs.append(root)
        if let info {
            let data = try PropertyListSerialization.data(
                fromPropertyList: info,
                format: .xml,
                options: 0
            )
            try data.write(to: contents.appendingPathComponent("Info.plist"))
        }
        return try XCTUnwrap(Bundle(url: root))
    }

    func testStampedBundleReportsItsDisplayVersion() throws {
        let bundle = try makeBundle(info: [
            "BobDisplayVersion": "0.1.0+926.gca8f86c",
            "CFBundleShortVersionString": "0.1.0",
        ])
        XCTAssertEqual(AppVersion.current(bundle: bundle), "0.1.0+926.gca8f86c")
    }

    func testBundleWithoutStampSaysUnstamped() throws {
        let bundle = try makeBundle(info: ["CFBundleShortVersionString": "0.1.0"])
        XCTAssertEqual(AppVersion.current(bundle: bundle), "0.1.0+unstamped")
    }

    func testBundleWithoutUsablePlistHasNoVersion() throws {
        XCTAssertNil(AppVersion.current(bundle: try makeBundle(info: nil)))
        XCTAssertNil(AppVersion.current(bundle: try makeBundle(info: [:])))
    }
}
