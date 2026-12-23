import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Hosted proof for the envelope pills: they arrive and refresh with the
/// independent walks report, never with the agenda.
@MainActor
final class GmailMarkPanelTests: XCTestCase {
    private let day = "2026-08-28"
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private var walksURL: URL { directory.appendingPathComponent("walks.json") }
    private var recordURL: URL { directory.appendingPathComponent("record") }

    private func fixtureURL(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
    }

    private func client(_ environment: [String: String]) -> BobProcessClient {
        BobProcessClient(
            executablePath: fixtureURL("fake-bob").path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
                .merging(environment) { $1 }
        )
    }

    /// Writes Bob's all-lit report for the agenda fixture's day with other
    /// envelope counts. A zero is a null pill, as in a real report.
    private func writeWalks(news: Int, due: Int, available: Bool = true) throws {
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: Data(contentsOf: fixtureURL("walks-gmail.json"))) as? [String: Any])
        json["date"] = day
        func pill(_ count: Int, _ label: String) -> Any {
            count == 0
                ? NSNull()
                : ["count": count, "label": "\(count) \(label)", "lines": ["New · Bo — job"]]
        }
        json["gmail_tasks"] =
            available
            ? [
                "available": true,
                "news": pill(news, "new or replied"),
                "due": pill(due, "due again"),
            ]
            : [
                "available": false, "reason": "unreadable vault",
                "news": NSNull(), "due": NSNull(),
            ]
        try JSONSerialization.data(withJSONObject: json).write(to: walksURL)
    }

    private struct Panel {
        let model: CapturePanelModel
        let walks: WalkAttentionStore

        @MainActor var pills: [String] {
            model.agendaPresentation?.gmailMarks.map {
                "\($0.kind == .news ? "news" : "due")\($0.count)"
            } ?? []
        }

        @MainActor var walkFamilies: [String] {
            model.agendaPresentation?.walkMarks.map(\.family) ?? []
        }
    }

    /// The agenda never answers here, so the pills arrive on the loading title.
    private func makePanel(debounce: TimeInterval = 0.05) -> Panel {
        let agendaStore = CaptureAgendaStore(
            vaultRootPath: "/tmp",
            today: { "2026-08-28" },
            workspaceCenter: NotificationCenter(),
            defaultCenter: NotificationCenter()
        )
        let walksStore = WalkAttentionStore(
            processClient: client([
                "FAKE_BOB_WALKS_FIXTURE": walksURL.path,
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]),
            vaultRootPath: "/vault",
            today: { "2026-08-28" },
            debounceInterval: { _ in debounce },
            workspaceCenter: NotificationCenter(),
            defaultCenter: NotificationCenter()
        )
        let model = CapturePanelModel(debounceNanoseconds: 0)
        // Without an agenda store the panel has no title row at all.
        model.agendaStore = agendaStore
        model.walkAttentionStore = walksStore
        // Until an agenda supplies its date, the panel plans on the local day.
        model.refreshAgendaPlan(today: day)
        return Panel(model: model, walks: walksStore)
    }

    private func waitUntil(
        timeout: TimeInterval = 10,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @escaping () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("Condition not met before timeout", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private var scans: Int {
        ((try? String(contentsOf: recordURL, encoding: .utf8)) ?? "")
            .split(separator: "\n")
            .filter { $0.hasPrefix("argv=") && $0.contains("walks") }
            .count
    }

    private func mailNoteChange(_ stem: String) -> VaultChangeBatch {
        VaultChangeBatch(paths: ["/vault/mail/2026/\(stem).md"])
    }

    func testVisibleMailEditsTrailIntoOneScanAndUpdateThePills() async throws {
        try writeWalks(news: 1, due: 0)
        let panel = makePanel(debounce: 0.3)
        panel.walks.refresh(reason: .launch)
        await waitUntil { panel.pills == ["news1"] }
        panel.walks.panelVisibilityDidChange(true)
        XCTAssertEqual(scans, 1)

        try writeWalks(news: 2, due: 1)
        panel.walks.vaultDidChange(mailNoteChange("one"))
        panel.walks.vaultDidChange(mailNoteChange("two"))
        await waitUntil { panel.pills == ["news2", "due1"] }
        XCTAssertEqual(scans, 2)

        // The last email task is answered, and no pill leaves a placeholder.
        try writeWalks(news: 0, due: 0)
        panel.walks.vaultDidChange(mailNoteChange("one"))
        await waitUntil { panel.pills.isEmpty }
        XCTAssertEqual(scans, 3)
        XCTAssertEqual(panel.walkFamilies, ["s", "w", "a", "b"])
    }

    func testHiddenMailEditsWaitForTheNextShow() async throws {
        try writeWalks(news: 1, due: 0)
        let panel = makePanel()
        panel.walks.refresh(reason: .launch)
        await waitUntil { panel.pills == ["news1"] }

        try writeWalks(news: 0, due: 4)
        panel.walks.vaultDidChange(mailNoteChange("one"))
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(scans, 1)
        XCTAssertEqual(panel.pills, ["news1"])

        panel.walks.panelVisibilityDidChange(true)
        await waitUntil { panel.pills == ["due4"] }
        XCTAssertEqual(scans, 2)
    }

    func testFailedRequestKeepsThePillsAndAFailedScanHidesThem() async throws {
        try writeWalks(news: 2, due: 1)
        let panel = makePanel()
        panel.walks.refresh(reason: .launch)
        await waitUntil { panel.pills == ["news2", "due1"] }

        let working = panel.walks.processClient
        panel.walks.processClient = client(["FAKE_BOB_WALKS_FAIL": "1"])
        panel.walks.refresh(reason: .recheck)
        await waitUntil {
            if case .stale = panel.walks.status { return true }
            return false
        }
        XCTAssertEqual(panel.pills, ["news2", "due1"])

        try writeWalks(news: 0, due: 0, available: false)
        panel.walks.processClient = working
        panel.walks.refresh(reason: .recheck)
        await waitUntil { panel.pills.isEmpty }
        XCTAssertEqual(panel.walks.status, .ready)
        XCTAssertEqual(panel.walkFamilies, ["s", "w", "a", "b"])
    }
}
