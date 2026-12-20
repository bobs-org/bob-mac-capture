import Foundation

/// Only a settled Bob dry run supplies the locator and the revision of
/// the on-disk recipe. Never derive project labels from paths.
public struct SaseProjectPreview: Hashable, Sendable {
    public let route: String
    public let blockID: String
    public let revision: String?

    public init?(_ capture: CaptureCommandSuccess) {
        guard let route = capture.inferredRoute, !route.isEmpty,
            let id = capture.blockID, !id.isEmpty,
            let record = capture.existingSaseBlock
        else { return nil }
        self.route = route
        blockID = id
        revision = record.revision
    }

    private struct Response: Decodable {
        struct Route: Decodable { let project: String? }
        let route: Route
    }

    public func project(executableOverride: String, bobEnvironment: [String: String]) async throws
        -> String?
    {
        let path = try SaseExecutableResolver().resolve(configuredOverride: executableOverride)
        // Reuse the bounded process runner, with separate state from every Bob lane.
        // Use Capture's vault and GUI path for the Bob subprocess while retaining
        // the settings that sase itself receives from the app.
        let environment = ProcessInfo.processInfo.environment.merging(bobEnvironment) { _, value in
            value
        }
        let client = BobProcessClient(executablePath: path, environment: environment)
        let output = try await client.run(
            arguments: ["bob", "preview", "--task", "\(route):\(blockID)", "-f", "json"],
            lane: "sase-project-preview")
        guard output.exitStatus == 0 else { return nil }
        let result = try JSONDecoder().decode(Response.self, from: Data(output.stdout.utf8))
        guard let label = result.route.project, !label.isEmpty else { return nil }
        return label
    }
}
