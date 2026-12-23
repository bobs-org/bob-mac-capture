import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Rendered-image review of the New snippet card and its receipts, beside the picker they
/// belong with.
@MainActor
final class CaptureSnippetCardDesignTests: XCTestCase {
    private typealias State = CaptureSnippetCardPresentationState

    private func wait(_ what: String, line: UInt = #line, _ isTrue: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !isTrue() {
            guard Date() < deadline else {
                return XCTFail("Timed out waiting until \(what)", line: line)
            }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    /// A card that snipstop answered about.
    private func card(
        _ trigger: String = "", _ text: String = "", check fixture: String? = nil,
        scope: SnipstopSaveScope = .global, snipstop given: FakeSnipstop? = nil
    ) async throws -> State {
        let snipstop = given ?? FakeSnipstop()
        let state = State(store: try RecordedSnipstop.store())
        state.makeClient = { snipstop }
        state.checkSettleNanoseconds = 0
        if let fixture {
            snipstop.onCheck = { _ in try RecordedSnipstop.reply(fixture) }
        }
        state.open(
            origin: .editor(selection: NSRange()), selection: "", isInRecipe: scope == .sase)
        state.setTrigger(trigger)
        state.setText(text)
        if !text.isEmpty {
            state.pressTab()
        }
        try await wait("the card is checked") {
            state.card?.checkRequest == nil && state.card?.destination.label != nil
        }
        return state
    }

    private func render(
        _ view: some View, name: String, size: CGSize, contrast: Bool = true
    ) throws {
        let kinds: [(String, ColorSchemeContrast)] =
            contrast ? [("", .standard), ("-contrast", .increased)] : [("", .standard)]
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for (suffix, contrast) in kinds {
                try RenderFixtureWriter.writeHosted(
                    view.environment(\._colorSchemeContrast, contrast),
                    name: name + suffix, size: size, appearance: appearance)
            }
        }
    }

    private func render(_ state: State, name: String, line: UInt = #line) throws {
        let height = CaptureSnippetCardHeightPolicy().idealHeight
        let view = CaptureSnippetCardView(state: state).frame(width: 520)
        XCTAssertEqual(
            NSHostingView(rootView: view).fittingSize.height, height, accuracy: 0.5, line: line)
        try render(
            view.padding(20), name: "capture-snippet-card-\(name)",
            size: CGSize(width: 560, height: height + 40))
    }

    func testRenderEveryStateOfTheCard() async throws {
        try render(try await card(), name: "empty")
        try render(
            try await card("cpan", "the capture panel", check: "check-ready"), name: "ready")
        try render(
            try await card("ctx", "see $1 for ${2:context}", check: "check-fields"),
            name: "fields")
        try render(try await card("cout", "text", check: "check-taken"), name: "collision")
        try render(
            try await card(
                "cb2", "one\ntwo\nthree\nfour", check: "check-multiline", scope: .sase),
            name: "multiline")
        // The longest sentences. The status line has room for only one line.
        for (name, scope) in [("missing", SnipstopSaveScope.global), ("missing-sase", .sase)] {
            try render(
                try await card(
                    "miss", "then #[nope]", check: "check-missing-target", scope: scope),
                name: name)
        }

        let busy = FakeSnipstop()
        busy.held = [.save]
        let saving = try await card(
            "cpan", "the capture panel", check: "check-ready", snipstop: busy)
        saving.pressReturn()
        XCTAssertEqual(saving.card?.status.sentence, "Saving…")
        try render(saving, name: "saving")
        busy.held = []

        let broken = FakeSnipstop()
        broken.onSave = { _ in try RecordedSnipstop.reply("save-chezmoi-missing") }
        broken.onDryRun = { try RecordedSnipstop.reply("publish-other-edits") }
        let failure = try await card(
            "cpan", "the capture panel", check: "check-ready", snipstop: broken)
        failure.pressReturn()
        try await wait("the save fails") { failure.card?.isLocked == false }
        try render(failure, name: "failure")

        let editing = try await card("cout", "text", check: "check-taken")
        editing.pressEdit()
        XCTAssertEqual(editing.card?.title, "Edit snippet")
        try render(editing, name: "edit")
    }

    /// The card takes the picker's place in the panel, so both must look like one family.
    func testRenderTheCardAndThePickerInThePanel() async throws {
        let harness = try await SnippetCardHarness(
            draft: "Ship the capture panel today", selection: NSRange(location: 5, length: 17))
        defer { harness.close() }
        let size = CGSize(width: 760, height: 420)
        try await harness.open()
        try harness.type("cpan")
        try await harness.waitForCheck()
        try render(
            CapturePanelView(model: harness.model), name: "capture-snippet-card-panel",
            size: size, contrast: false)
        try harness.pressEscape()
        harness.controller.openSnippetPicker()
        try render(
            CapturePanelView(model: harness.model), name: "capture-snippet-card-panel-picker",
            size: size, contrast: false)
        harness.model.updateSnippetPickerQuery("cpan")
        XCTAssertEqual(harness.model.snippetPickerNewTrigger, "cpan")
        try render(
            CapturePanelView(model: harness.model),
            name: "capture-snippet-card-panel-picker-new", size: size, contrast: false)
    }

    /// Settings › Snippets keeps what the receipt said.
    func testRenderTheLastPublishInSettings() async throws {
        let results: [(String, String?)] = [
            ("none", nil), ("pushed", "publish-pushed"), ("held", "publish-other-commits"),
            ("unreachable", "publish-unreachable"),
        ]
        for (name, fixture) in results {
            let snipstop = FakeSnipstop()
            let publisher = SnippetPublisher(makeClient: { snipstop })
            publisher.announce = { _ in }
            if let fixture {
                snipstop.onPublish = { _ in
                    try RecordedSnipstop.reply(fixture, ["destination": "someone/dotfiles"])
                }
                publisher.saved("cpan", isLive: true)
                try await wait("the publish ends") { !publisher.queue.isRunning }
                publisher.dismissReceipt()
            }
            let form = Form {
                Section("Snippets") {
                    LabeledContent("Catalog status", value: "231 snippets · 1a2b3c4d")
                    SettingsSnippetPublishRow(publisher: publisher)
                }
            }
            try render(
                form.formStyle(.columns).padding(20).frame(width: 620),
                name: "settings-snippet-publish-\(name)",
                size: CGSize(width: 620, height: 170), contrast: false)
        }
    }

    func testRenderEveryReceipt() async throws {
        let github = ["destination": "someone/dotfiles"]
        let receipts: [(String, String?, [String: Any])] = [
            ("ready", nil, [:]),
            ("pushed", "publish-pushed", github),
            ("other-edits", "publish-other-edits", github),
            ("other-commits", "publish-other-commits", github),
            ("unreachable", "publish-unreachable", github),
            ("not-in-repo", "publish-not-in-repo", [:]),
        ]
        for (name, fixture, changes) in receipts {
            let model = CapturePanelModel(snipstopCatalogStore: try RecordedSnipstop.store())
            let snipstop = FakeSnipstop()
            model.snippetPublisher.makeClient = { snipstop }
            model.snippetPublisher.announce = { _ in }
            if let fixture {
                snipstop.onPublish = { _ in try RecordedSnipstop.reply(fixture, changes) }
            } else {
                snipstop.held = [.publish]
            }
            model.adoptEditorPlainTextIfChanged("Ship the capture panel today")
            model.snippetPublisher.saved("cpan", isLive: true)
            if fixture != nil {
                try await wait("the publish ends") { !model.snippetPublisher.queue.isRunning }
            }
            XCTAssertNotNil(model.snippetPublisher.receipt, name)
            try render(
                CapturePanelView(model: model), name: "capture-snippet-receipt-\(name)",
                size: CGSize(width: 760, height: 180), contrast: false)
            snipstop.held = []
        }
    }
}
