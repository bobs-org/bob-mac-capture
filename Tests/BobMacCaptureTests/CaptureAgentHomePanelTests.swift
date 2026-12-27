import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// The panel gives a task tagged `#agent` a home and a name before it captures.
/// fake-bob replays real Bob replies from
/// `Scripts/generate-agent-home-fixtures.sh`, keyed by draft.
@MainActor
final class CaptureAgentHomePanelTests: XCTestCase {
    private static let agentHomeKey = "agentHomeLastUsed"
    private static let refParentKey = "refFileUnderLastUsedParent"
    private static let task = "Fix the nightly sync %o:agent"
    private static let filed = "\(task) @sase_bob^fix-nightly-sync-2"

    private let record = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)

    override func setUp() {
        super.setUp()
        Self.clearDefaults()
        UserDefaults.standard.set("sase_bob", forKey: Self.agentHomeKey)
        UserDefaults.standard.set("books", forKey: Self.refParentKey)
    }

    override func tearDown() {
        Self.clearDefaults()
        for suffix in ["", ".agent-names-held"] {
            try? FileManager.default.removeItem(atPath: record.path + suffix)
        }
        super.tearDown()
    }

    nonisolated private static func clearDefaults() {
        for key in [agentHomeKey, refParentKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    // MARK: Asking

    func testReturnAsksForAHomeAndANameAndThenCapturesOnce() async throws {
        let model = try await openedCard(Self.task)
        // The last agent home leads. The last reference parent has no say.
        XCTAssertEqual(
            model.refParentPicker?.orderedTargets.map(\.route),
            ["sase_bob", "books", "dev", "sase"])
        XCTAssertEqual(model.focusRequest.target, .refParentFilter)
        XCTAssertTrue(model.editorInputLocked)
        try await settleCard(model)
        XCTAssertEqual(model.refParentPicker?.agent?.name, "fix-nightly-sync-2")
        XCTAssertEqual(
            model.refParentPicker?.agentStatusLine?.text,
            "🍅 links under FIX · plan 11 → 12 of 13")
        XCTAssertEqual(model.plainDraft, Self.task)
        XCTAssertEqual(writes(), 0)

        model.confirmRefParentPicker()
        XCTAssertFalse(model.refParentPickerVisible)
        XCTAssertEqual(model.plainDraft, Self.filed)
        try await waitUntil { model.plainDraft.isEmpty && !model.isSubmitting }
        XCTAssertEqual(writes(), 1)
        XCTAssertTrue(model.statusText.hasSuffix("🍅 linked under FIX"), model.statusText)
        XCTAssertEqual(UserDefaults.standard.string(forKey: Self.agentHomeKey), "sase_bob")
        XCTAssertEqual(UserDefaults.standard.string(forKey: Self.refParentKey), "books")
    }

    func testReturnBeforeTheNameArrivesWaitsForIt() async throws {
        let model = try await previewed(Self.task)
        try holdNames(true)
        model.submit(openAfterCapture: false)
        XCTAssertEqual(model.refParentPicker?.agentReadiness, .waiting)
        model.confirmRefParentPicker()
        XCTAssertTrue(model.refParentPickerVisible)
        XCTAssertEqual(model.plainDraft, Self.task)

        try holdNames(false)
        try await waitUntil { model.plainDraft.isEmpty && !model.isSubmitting }
        XCTAssertEqual(writes(), 1)
    }

    func testAChangeDropsAWaitingReturn() async throws {
        let model = try await previewed(Self.task)
        try holdNames(true)
        model.submit(openAfterCapture: false)
        model.confirmRefParentPicker()
        model.moveRefParentPickerHighlight(by: 1)
        try holdNames(false)
        try await settleCard(model)

        XCTAssertTrue(model.refParentPickerVisible)
        XCTAssertEqual(model.refParentPicker?.agentHome, "books")
        XCTAssertEqual(model.refParentPicker?.agent?.name, "fix-nightly-sync")
        XCTAssertEqual(model.plainDraft, Self.task)
        XCTAssertEqual(writes(), 0)
    }

    func testEscapeLeavesTheDraftAndReturnAsksAgain() async throws {
        let model = try await openedCard(Self.task)
        model.updateAgentCardName("mine")
        model.cancelRefParentPicker()
        XCTAssertFalse(model.refParentPickerVisible)
        XCTAssertFalse(model.editorInputLocked)
        XCTAssertEqual(model.plainDraft, Self.task)
        XCTAssertEqual(model.statusText, "🤖 Needs a home and a name")
        XCTAssertEqual(model.focusRequest.target, .editor)

        model.submit(openAfterCapture: false)
        XCTAssertTrue(model.refParentPickerVisible)
        try await settleCard(model)
        XCTAssertEqual(model.refParentPicker?.agent?.name, "fix-nightly-sync-2")
        XCTAssertEqual(writes(), 0)
    }

    func testAUsedNameHoldsReturn() async throws {
        let model = try await openedCard(Self.task)
        try await settleCard(model)
        model.updateAgentCardName("fix-nightly-sync")
        model.confirmRefParentPicker()
        XCTAssertTrue(model.refParentPickerVisible)
        XCTAssertTrue(
            model.statusText.hasPrefix("^fix-nightly-sync is already used"), model.statusText)
        XCTAssertEqual(model.plainDraft, Self.task)
        XCTAssertEqual(writes(), 0)
    }

    func testAMissingNameIsOneFieldAndOneReturn() async throws {
        let model = try await openedCard("\(Self.task) @sase_bob")
        XCTAssertEqual(model.refParentPicker?.agent?.headerTitle, "Give this task a name")
        XCTAssertEqual(model.focusRequest.target, .taskIDPromptBlockID)
        model.confirmRefParentPicker()
        XCTAssertEqual(model.plainDraft, Self.filed)
        try await waitUntil { model.plainDraft.isEmpty && !model.isSubmitting }
        XCTAssertEqual(writes(), 1)
    }

    func testSeveralTasksAreAskedOneAtATimeAndWrittenOnce() async throws {
        UserDefaults.standard.set("dev", forKey: Self.agentHomeKey)
        let model = try await openedCard(
            "Plan the trip %o:agent\n\nPay the bill %o:agent @books^bill\n\n"
                + "Call Ada %o:agent @dev")
        XCTAssertEqual(
            model.refParentPicker?.contextLine, "Plan the trip · 1 more after this")
        try await settleCard(model)
        model.confirmRefParentPicker()
        try await waitUntil { model.refParentPicker?.agent?.need.title == "Call Ada" }
        XCTAssertEqual(writes(), 0)

        model.confirmRefParentPicker()
        try await waitUntil { model.plainDraft.isEmpty && !model.isSubmitting }
        XCTAssertEqual(writes(), 1)
        XCTAssertTrue(
            model.statusText.hasSuffix("🍅 linked under READ · 3 tasks"), model.statusText)
    }

    func testTheCardUsesOneProcessAtATimeAndAsksNothingTwice() async throws {
        let model = try await openedCard(Self.task)
        try await settleCard(model)
        for delta in [1, -1, 1, -1] {
            model.moveRefParentPickerHighlight(by: delta)
            try await settleCard(model)
        }
        for home in ["sase_bob", "books"] {
            XCTAssertEqual(calls("capture-complete", "\(Self.task) @\(home)^"), 1, home)
        }
        XCTAssertEqual(calls("capture --dry-run", Self.filed), 1)
    }

    // MARK: Fields

    func testCaretAndAtMoveTheKeyboardBetweenTheFields() async throws {
        let model = try await openedCard(Self.task)
        let window = try hostCard(model)
        defer { window.close() }
        try await waitUntil { Self.homeField(in: window)?.holdsFirstResponder == true }

        model.updateRefParentPickerFilter("sase_^")
        XCTAssertEqual(model.refParentPicker?.filterText, "sase_")
        try await waitUntil {
            CapturePanelController.findBlockIDField(in: window.contentView)?
                .holdsFirstResponder == true
        }
        try await settleCard(model)
        try await waitUntil {
            CapturePanelController.findBlockIDField(in: window.contentView)?.stringValue
                == "fix-nightly-sync-2"
        }

        model.updateAgentCardName("fix@")
        XCTAssertEqual(model.refParentPicker?.agent?.name, "fix")
        try await waitUntil { Self.homeField(in: window)?.holdsFirstResponder == true }
    }

    func testAClickedFieldKeepsTheKeyboardWhenBobAnswers() async throws {
        let model = try await openedCard(Self.task)
        try await settleCard(model)
        let window = try hostCard(model)
        defer { window.close() }
        try await waitUntil { Self.homeField(in: window)?.holdsFirstResponder == true }

        let name = try XCTUnwrap(
            CapturePanelController.findBlockIDField(in: window.contentView))
        XCTAssertTrue(window.makeFirstResponder(name))
        XCTAssertEqual(model.refParentPicker?.agent?.field, .name)
        XCTAssertEqual(model.focusRequest.target, .taskIDPromptBlockID)

        model.moveRefParentPickerHighlight(by: 1)
        try await settleCard(model)
        try await waitUntil { name.stringValue == "fix-nightly-sync" }
        XCTAssertTrue(name.holdsFirstResponder)
    }

    func testRouterGivesTheAgentCardItsOwnKeys() {
        let router = CaptureKeyCommandRouter()
        func command(
            _ key: UInt16, _ modifiers: NSEvent.ModifierFlags = [], inField: Bool = true
        ) -> CaptureKeyCommand? {
            router.command(
                for: keyEvent(key, modifiers: modifiers),
                context: CaptureKeyRoutingContext(
                    refParentPickerVisible: true, refParentPickerFilterFocused: inField,
                    refParentPickerIsAgent: true))
        }
        XCTAssertEqual(command(48), .nextAgentCardName)
        XCTAssertEqual(command(48, .shift), .previousAgentCardName)
        XCTAssertEqual(command(36), .confirmRefParentPicker)
        XCTAssertEqual(command(36, .control), .confirmRefParentPickerAndOpen)
        XCTAssertEqual(command(36, [.control, .shift]), .confirmRefParentPickerAndCopy)
        // Each task gets its own name, so there is no answer for the rest.
        XCTAssertEqual(command(36, .shift), .consumeKey)
        XCTAssertEqual(command(125), .nextRefParentRoute)
        XCTAssertEqual(command(35, .control), .previousRefParentRoute)
        XCTAssertEqual(command(53), .cancelRefParentPicker)
        XCTAssertEqual(command(33, .control), .cancelRefParentPicker)
        XCTAssertNil(command(12))
        XCTAssertEqual(command(12, inField: false), .cancelRefParentPicker)
        // File under has no name, so Tab stays what it was there.
        XCTAssertNil(
            router.command(
                for: keyEvent(48), context: CaptureKeyRoutingContext(refParentPickerVisible: true)))
    }

    // MARK: Refusals and older Bob

    func testABobWithoutTheHandoffCapturesAsBefore() async throws {
        let model = makeModel(["FAKE_BOB_AGENT_HOME": ""])
        try await preview(Self.task, on: model)
        XCTAssertNil(model.previewResult?.agentHandoff)
        model.submit(openAfterCapture: false)
        XCTAssertFalse(model.refParentPickerVisible)
        try await waitUntil { model.plainDraft.isEmpty && !model.isSubmitting }
        XCTAssertEqual(writes(), 1)
    }

    func testARefusedCaptureOpensTheCard() async throws {
        let model = makeModel([
            "FAKE_BOB_AGENT_HOME": "",
            "FAKE_BOB_CAPTURE_WRITE_STDOUT": try reply("write", Self.task),
            "FAKE_BOB_CAPTURE_WRITE_EXIT": "2",
        ])
        try await preview(Self.task, on: model)
        model.submit(openAfterCapture: false)
        try await waitUntil { model.refParentPickerVisible }
        XCTAssertEqual(model.refParentPicker?.agent?.need.text, "🤖 Needs a home and a name")
        XCTAssertEqual(model.plainDraft, Self.task)
        XCTAssertNil(model.errorMessage)
    }

    func testBobsWordsShowWhereTheCardCannotAnswer() async throws {
        let draft = "Fix {0} @books %o:agent %t\n\nthis\nthat"
        let model = makeModel()
        try await preview(draft, on: model)
        model.submit(openAfterCapture: false)
        try await waitUntil { model.errorMessage != nil }
        XCTAssertFalse(model.refParentPickerVisible)
        XCTAssertEqual(model.plainDraft, draft)
        let message = try XCTUnwrap(model.errorMessage)
        XCTAssertTrue(message.contains("\"Fix this\" (line 3) needs a name — add `^fix`"), message)
        XCTAssertFalse(message.contains("bob capture"), message)
    }

    // MARK: Inbox

    func testATaskInAnInboxMovesOutAndCannotBeKept() async throws {
        let model = makeModel()
        try await preview("@mac_inbox+sort-mail %o:agent", on: model)
        model.submit(openAfterCapture: false)
        XCTAssertFalse(model.refParentPickerVisible)
        XCTAssertTrue(model.inboxRouteChoiceVisible)

        model.keepInboxRouteCandidate()
        XCTAssertTrue(model.inboxRouteChoiceVisible)
        XCTAssertTrue(model.statusText.contains("cannot stay in mac_inbox"), model.statusText)
        XCTAssertEqual(writes(), 0)

        model.selectInboxRouteDestination("sase.md")
        model.confirmInboxRouteChoice()
        try await waitUntil { model.plainDraft.isEmpty && !model.isSubmitting }
        XCTAssertEqual(writes(), 1)
        XCTAssertTrue(model.statusText.hasSuffix("🍅 linked under READ"), model.statusText)
        XCTAssertEqual(UserDefaults.standard.string(forKey: Self.agentHomeKey), "sase")
    }

    // MARK: Notice and pictures

    func testTheNoticeEndsWithBobsLinkLine() throws {
        let data = Data(try reply("write", Self.filed).utf8)
        let success = try JSONDecoder().decode(CaptureCommandSuccess.self, from: data)
        let lines = CaptureAgentPresentation.linkLines(success.agentHandoff?.dayLinks ?? [])
            .map(\.text)
        let content = NotificationService.successContent(captures: [success], agentLines: lines)
        XCTAssertTrue(content.body.hasSuffix("\n🍅 linked under FIX"), content.body)
    }

    func testHeightFollowsWhatCanBeEdited() async throws {
        let both = try await openedCard(Self.task)
        let name = try await openedCard("\(Self.task) @sase_bob")
        let bothHeight = CaptureRefParentPickerHeightPolicy(
            picker: try XCTUnwrap(both.refParentPicker))
        let nameHeight = CaptureRefParentPickerHeightPolicy(
            picker: try XCTUnwrap(name.refParentPicker))
        XCTAssertEqual(nameHeight.listViewportHeight, 0)
        XCTAssertEqual(nameHeight.idealHeight, nameHeight.minimumVisibleHeight)
        XCTAssertEqual(
            bothHeight.idealHeight - nameHeight.idealHeight, bothHeight.listViewportHeight)

        both.updateRefParentPickerFilter("nowhere")
        XCTAssertEqual(
            CaptureRefParentPickerHeightPolicy(picker: try XCTUnwrap(both.refParentPicker)),
            bothHeight)
    }

    func testRenderCardStatesInLightAndDark() async throws {
        guard ProcessInfo.processInfo.environment["BOB_MAC_CAPTURE_RENDER_DIR"]?.isEmpty == false
        else {
            throw XCTSkip("Set BOB_MAC_CAPTURE_RENDER_DIR to render the agent card.")
        }
        let model = try await openedCard(Self.task)
        try await settleCard(model)
        model.updateRefParentPickerFilter("sase")
        try await settleCard(model)
        try renderCard(model, "home-and-name")
        model.moveRefParentPickerHighlight(by: 1)
        try renderCard(model, "next-home-loading")
        try await settleCard(model)
        model.moveRefParentPickerHighlight(by: -1)
        model.updateAgentCardName("fix-nightly-sync")
        try renderCard(model, "used-name")
        try renderCard(try await openedCard("\(Self.task) @sase_bob"), "name-only")
        try renderCard(
            try await openedCard("@mac_inbox^mail-rules Write mail rules %o:agent"), "home-only")

        let inbox = makeModel()
        try await preview("@mac_inbox+sort-mail %o:agent", on: inbox)
        inbox.submit(openAfterCapture: false)
        let choice = try XCTUnwrap(inbox.inboxRouteChoice)
        try render(
            VStack(spacing: 12) {
                CaptureInboxRouteChoiceCard(model: inbox, choice: choice, previewMode: true)
                CaptureInboxRouteChoiceFooter(model: inbox)
            }
            .padding(18), "inbox-must-move")
    }

    func testRenderThePanelInLightAndDark() async throws {
        guard ProcessInfo.processInfo.environment["BOB_MAC_CAPTURE_RENDER_DIR"]?.isEmpty == false
        else {
            throw XCTSkip("Set BOB_MAC_CAPTURE_RENDER_DIR to render the agent card.")
        }
        for (name, draft) in [
            ("needs", Self.task), ("links", Self.filed),
            ("blocked", "Ship it %s3 %o:agent @sase_bob^ship-it"),
        ] {
            let model = try await previewed(draft)
            try renderPanel(model, "preview-\(name)")
        }
        let model = try await openedCard(Self.task)
        try await settleCard(model)
        try renderPanel(model, "open")
    }

    // MARK: Helpers

    private func makeModel(_ extra: [String: String] = [:]) -> CapturePanelModel {
        let environment = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_AGENT_HOME": "1",
            "FAKE_BOB_RECORD_PATH": record.path,
        ].merging(extra) { _, new in new }
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: Self.fixtures.appendingPathComponent("fake-bob").path,
                environment: environment),
            debounceNanoseconds: 0)
        let targets = try? JSONDecoder().decode(
            CaptureTargetsResponse.self, from: Data(reply("named", "targets").utf8))
        model.updateTargetCacheSnapshot(
            CaptureTargetsSnapshot(
                targets: targets, refreshedAt: Date(), stale: false, errorDescription: nil))
        return model
    }

    /// `draft` on screen with Bob's preview of it, ready for Return.
    private func preview(_ draft: String, on model: CapturePanelModel) async throws {
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        try await waitUntil { model.previewResult != nil && !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
    }

    private func previewed(_ draft: String) async throws -> CapturePanelModel {
        let model = makeModel()
        try await preview(draft, on: model)
        return model
    }

    private func openedCard(_ draft: String) async throws -> CapturePanelModel {
        let model = try await previewed(draft)
        model.submit(openAfterCapture: false)
        XCTAssertEqual(model.refParentPicker?.isAgent, true)
        return model
    }

    /// Waits until the card has nothing left to ask Bob.
    private func settleCard(
        _ model: CapturePanelModel, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        try await waitUntil(file: file, line: line) {
            model.refParentPicker.map { $0.agentRequest == nil } ?? false
        }
    }

    private func holdNames(_ hold: Bool) throws {
        let url = URL(fileURLWithPath: record.path + ".agent-names-held")
        if hold {
            try Data().write(to: url)
        } else {
            try FileManager.default.removeItem(at: url)
        }
    }

    private func recordLines() -> [Substring] {
        ((try? String(contentsOf: record, encoding: .utf8)) ?? "").split(separator: "\n")
    }

    /// How often Bob was asked to capture for real.
    private func writes() -> Int {
        recordLines().filter {
            $0.hasPrefix("argv=capture --") && !$0.contains("--dry-run")
        }.count
    }

    private func calls(_ command: String, _ draft: String) -> Int {
        recordLines().filter {
            $0.hasPrefix("argv=\(command) ") && $0.hasSuffix(" -- \(draft)")
        }.count
    }

    private static var fixtures: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
    }

    private func reply(_ command: String, _ draft: String) throws -> String {
        let data = try Data(
            contentsOf: Self.fixtures.appendingPathComponent("agent-home-replies.json"))
        let root = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: data) as? [String: [String: Any]])
        let reply = try XCTUnwrap(root[command]?[draft], "no \(command) for \(draft)")
        return String(
            decoding: try JSONSerialization.data(withJSONObject: reply), as: UTF8.self)
    }

    private struct HostedCard: View {
        @ObservedObject var model: CapturePanelModel

        var body: some View {
            if let picker = model.refParentPicker {
                CaptureRefParentPickerCard(model: model, picker: picker)
            }
        }
    }

    private func hostCard(_ model: CapturePanelModel) throws -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 360), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: HostedCard(model: model))
        window.makeKeyAndOrderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    private static func homeField(in window: NSWindow) -> CapturePickerFilterNSTextField? {
        CapturePanelController.findPickerFilterField(
            in: window.contentView,
            identifier: refParentPickerFilterFieldAccessibilityIdentifier,
            firstResponder: window.firstResponder)
    }

    private func renderCard(_ model: CapturePanelModel, _ name: String) throws {
        let picker = try XCTUnwrap(model.refParentPicker)
        try render(
            VStack(spacing: 12) {
                CaptureRefParentPickerCard(model: model, picker: picker, previewMode: true)
                CaptureRefParentPickerFooter(model: model)
            }
            .padding(18), name)
    }

    private func render(_ view: some View, _ name: String) throws {
        for (suffix, width) in [
            ("wide", CGFloat(760)), ("minimum", CapturePanelLayout.panelMinimumContentWidth),
        ] {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                try RenderFixtureWriter.write(
                    view, name: "agent-card-\(name)-\(suffix)", width: width,
                    appearance: appearance)
            }
        }
    }

    private func renderPanel(_ model: CapturePanelModel, _ name: String) throws {
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            try RenderFixtureWriter.writeHosted(
                CapturePanelView(model: model), name: "agent-panel-\(name)",
                size: CGSize(width: 680, height: 560), appearance: appearance)
        }
    }

    private func keyEvent(
        _ keyCode: UInt16, modifiers: NSEvent.ModifierFlags = []
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
            isARepeat: false, keyCode: keyCode)!
    }

    private func waitUntil(
        timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line,
        _ condition: @escaping @MainActor () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("Condition not met before timeout", file: file, line: line)
    }
}
