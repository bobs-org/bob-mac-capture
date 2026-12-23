import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Replies recorded from the real snipstop, with some fields replaced.
enum RecordedSnipstop {
    static func reply<Reply: Decodable>(
        _ fixture: String, _ changes: [String: Any] = [:]
    ) throws -> Reply {
        let data = try Data(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures/snippet-authoring/\(fixture).json"))
        guard !changes.isEmpty else { return try JSONDecoder().decode(Reply.self, from: data) }
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.merge(changes) { $1 }
        return try JSONDecoder().decode(
            Reply.self, from: JSONSerialization.data(withJSONObject: object))
    }

    /// The catalogs right before `save-add`. No executable can be found, so nothing here
    /// ever reads or writes a real one.
    @MainActor
    static func store() throws -> SnipstopCatalogStore {
        func snapshot(_ profile: String) throws -> SnipstopCatalogSnapshot {
            let export: SnipstopExportDocument = try reply("export-\(profile)-before-add")
            return try export.validatedSnapshot(expectedProfile: profile)
        }
        return SnipstopCatalogStore(
            executableOverride: "/nonexistent/snipstop",
            environment: ["PATH": "/usr/bin:/bin"],
            homeDirectory: FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true),
            initialSnapshot: try snapshot("capture"),
            initialSaseScopeSnapshot: try snapshot("sase"))
    }
}

/// Answers like snipstop with the starting catalog, and remembers what it was asked.
@MainActor
final class FakeSnipstop: SnipstopAuthoringClient {
    enum Command: CaseIterable {
        case escape
        case check
        case save
        case dryRun
        case publish
    }

    private(set) var checks: [SnipstopSaveRequest] = []
    private(set) var saves: [SnipstopSaveRequest] = []
    private(set) var publishes: [SnipstopPublishRequest] = []
    /// These commands do not answer until they are taken out.
    var held: Set<Command> = []

    var onEscape: (String) throws -> SnipstopEscapeReply = { _ in
        try RecordedSnipstop.reply("escape-money")
    }
    var onCheck: (SnipstopSaveRequest) throws -> SnipstopSaveReply = { request in
        try RecordedSnipstop.reply(request.trigger == "cout" ? "check-taken" : "check-ready")
    }
    var onSave: (SnipstopSaveRequest) throws -> SnipstopSaveReply = { _ in
        try RecordedSnipstop.reply("save-add")
    }
    var onDryRun: () throws -> SnipstopPublishReply = {
        try RecordedSnipstop.reply(
            "publish-dry-run-clean", ["destination": "someone/dotfiles"])
    }
    var onPublish: (SnipstopPublishRequest) throws -> SnipstopPublishReply = { _ in
        try RecordedSnipstop.reply("publish-pushed", ["destination": "someone/dotfiles"])
    }

    private func answer(_ command: Command) async {
        while held.contains(command), !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 2_000_000)
        }
    }

    func escape(_ text: String) async throws -> SnipstopEscapeReply {
        await answer(.escape)
        return try onEscape(text)
    }

    func check(_ request: SnipstopSaveRequest) async throws -> SnipstopSaveReply {
        checks.append(request)
        await answer(.check)
        return try onCheck(request)
    }

    func save(_ request: SnipstopSaveRequest) async throws -> SnipstopSaveReply {
        saves.append(request)
        await answer(.save)
        return try onSave(request)
    }

    func publish(_ request: SnipstopPublishRequest) async throws -> SnipstopPublishReply {
        guard !request.isDryRun else {
            await answer(.dryRun)
            return try onDryRun()
        }
        publishes.append(request)
        await answer(.publish)
        return try onPublish(request)
    }
}

/// The real capture panel with a draft in it, and a fake snipstop behind the card.
@MainActor
final class SnippetCardHarness {
    let snipstop = FakeSnipstop()
    let model: CapturePanelModel
    let controller: CapturePanelController
    let panel: NSPanel
    private(set) var editor = NSTextView()
    private(set) var announcements: [String] = []
    /// What the app's own catalog says about a save, and whether it answers yet.
    var isLive = true
    var holdsLive = false

    var card: CaptureSnippetCardState? { model.snippetCard.card }
    var receipt: String? { model.snippetPublisher.receipt?.sentence }

    /// With a `store`, the card waits for that store's own exports to show a save.
    init(
        draft: String = "", selection: NSRange = NSRange(), store: SnipstopCatalogStore? = nil
    ) async throws {
        model = CapturePanelModel(
            snipstopCatalogStore: try store ?? RecordedSnipstop.store())
        controller = CapturePanelController(model: model)
        panel = controller.makePanelIfNeeded()
        let snipstop = snipstop
        model.snippetCard.makeClient = { snipstop }
        model.snippetCard.checkSettleNanoseconds = 1_000_000
        model.snippetPublisher.makeClient = { snipstop }
        if store == nil {
            model.snippetCard.refreshUntilLive = { [weak self] _ in
                while self?.holdsLive == true {
                    try? await Task.sleep(nanoseconds: 2_000_000)
                }
                return self?.isLive ?? false
            }
        }
        model.snippetPublisher.announce = { [weak self] in self?.announcements.append($0) }
        controller.show()
        editor = try await wait("the draft editor is shown") {
            CapturePanelController.draftEditorTextView(
                panel: panel, cachedEditor: nil, expectedText: "")
        }
        _ = panel.makeFirstResponder(editor)
        if !draft.isEmpty {
            editor.insertText(draft, replacementRange: NSRange())
            try await wait("the draft is adopted") { model.plainDraft == draft }
        }
        editor.setSelectedRange(selection)
    }

    func close() {
        panel.orderOut(nil)
    }

    // MARK: - Waiting

    func wait(_ what: String, line: UInt = #line, _ isTrue: () -> Bool) async throws {
        let _: Bool = try await wait(what, line: line) { isTrue() ? true : nil }
    }

    func wait<Value>(
        _ what: String, line: UInt = #line, _ value: () -> Value?
    ) async throws -> Value {
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            panel.contentView?.layoutSubtreeIfNeeded()
            if let value = value() { return value }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        return try XCTUnwrap(value(), "Timed out waiting until \(what)", line: line)
    }

    /// Lets everything that can happen by itself happen.
    func settle() async throws {
        for _ in 0..<10 {
            panel.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    // MARK: - Keys

    /// A key-down the way the panel gets it: the local monitor first, then AppKit. Returns
    /// whether AppKit got it.
    @discardableResult
    func press(
        _ code: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags = [],
        isRepeat: Bool = false
    ) throws -> Bool {
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: isRepeat, keyCode: code))
        guard let passed = controller.handleMonitoredEvent(event) else { return false }
        panel.sendEvent(passed)
        return true
    }

    /// Types letters and digits. The key code does not matter for them.
    func type(_ text: String) throws {
        for character in text {
            try press(character == "q" ? 12 : 200, String(character))
        }
    }

    @discardableResult
    func pressReturn(_ modifiers: NSEvent.ModifierFlags = [], isRepeat: Bool = false) throws
        -> Bool
    {
        try press(36, "\r", modifiers, isRepeat: isRepeat)
    }

    func pressTab(_ modifiers: NSEvent.ModifierFlags = []) throws {
        try press(48, "\t", modifiers)
    }

    func pressEscape(isRepeat: Bool = false) throws {
        try press(53, "\u{1b}", isRepeat: isRepeat)
    }

    // MARK: - The picker

    /// Control-G S.
    func openPicker(typing query: String = "") async throws {
        try press(5, "\u{7}", .control)
        try press(1, "s")
        try await wait("the filter has the keyboard") { filterField != nil }
        try type(query)
        try await wait("the picker is filtered") { model.snippetPickerQuery == query }
    }

    func pressCommandN(isRepeat: Bool = false) throws {
        XCTAssertFalse(try press(45, "n", .command, isRepeat: isRepeat))
    }

    /// The picker's filter field, while it has the keyboard.
    var filterField: CapturePickerFilterNSTextField? {
        CapturePanelController.findPickerFilterField(
            in: panel.contentView,
            identifier: snippetPickerFilterFieldAccessibilityIdentifier,
            firstResponder: panel.firstResponder
        ).flatMap { $0.holdsFirstResponder ? $0 : nil }
    }

    // MARK: - The card

    /// Control-G T, without waiting for the card to be on screen.
    func pressOpen() throws {
        try press(5, "\u{7}", .control)
        try press(17, "t")
    }

    func open() async throws {
        try pressOpen()
        try await wait("Trigger has the keyboard") { focus == .trigger }
    }

    /// A card holding these texts, checked by snipstop.
    func open(_ trigger: String, _ text: String) async throws {
        try await open()
        try type(trigger)
        try pressTab()
        try await wait("Text has the keyboard") { focus == .text }
        try type(text)
        try await waitForCheck()
    }

    func pressEdit() throws {
        XCTAssertFalse(try press(14, "e", .command))
    }

    func waitForCheck(line: UInt = #line) async throws {
        try await wait("the card is checked", line: line) {
            !snipstop.checks.isEmpty && card?.checkRequest == nil
        }
    }

    var triggerField: CaptureSnippetTriggerNSTextField? {
        firstSubview(in: panel.contentView)
    }

    var textField: CaptureSnippetTextNSTextView? {
        firstSubview(in: panel.contentView)
    }

    /// The card's field that really has the keyboard.
    var focus: CaptureSnippetCardState.Field? {
        if let textField, panel.firstResponder === textField { return .text }
        return triggerField?.holdsFirstResponder == true ? .trigger : nil
    }

    private func firstSubview<Match: NSView>(in view: NSView?) -> Match? {
        guard let view else { return nil }
        if let match = view as? Match { return match }
        for subview in view.subviews {
            if let match: Match = firstSubview(in: subview) { return match }
        }
        return nil
    }
}
