import AppKit
import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

/// One capture panel model over `fake-bob`, shared by the Go To suites.
///
/// `fake-bob` rejects a `--goto` request that carries any query text, so every
/// test here also proves that Go To never sends the draft.
@MainActor
struct GotoPanelFixture {
    /// One-shot controls for the next open or closed task request.
    enum Marker: String, CaseIterable {
        case delayClosed = "FAKE_BOB_GOTO_DELAY_CLOSED_MARKER"
        case delayOpen = "FAKE_BOB_GOTO_DELAY_OPEN_MARKER"
        case failClosed = "FAKE_BOB_GOTO_FAIL_CLOSED_MARKER"
        case failOpen = "FAKE_BOB_GOTO_FAIL_OPEN_MARKER"
        case unsupportedClosed = "FAKE_BOB_GOTO_UNSUPPORTED_CLOSED_MARKER"
    }

    static let openTasks = request("tasks")
    static let closedTasks = request("tasks --closed-tasks")
    static let livingNotes = request("notes")
    static let archivedNotes = request("notes --archived-notes")
    static let taskRowCount = 8
    static let closedTaskRowCount = 3
    static let noteRowCount = 5
    static let archivedNoteRowCount = 6

    let model: CapturePanelModel
    let recordURL: URL

    init(
        stash: CanceledDraftStash? = nil,
        store: NoteGotoOpenLogStore? = nil,
        environment extra: [String: String] = [:]
    ) throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        self.recordURL = recordURL
        var environment = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_RECORD_PATH": recordURL.path,
            "FAKE_BOB_GOTO_DELAY_SECONDS": "0.4",
        ]
        for marker in Marker.allCases {
            environment[marker.rawValue] = Self.url(of: marker, recordURL: recordURL).path
        }
        environment.merge(extra) { _, replacement in replacement }
        model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: Self.fakeBobPath,
                environment: environment
            ),
            debounceNanoseconds: 5_000_000,
            canceledDraftStash: stash ?? CanceledDraftStash(capacity: 10),
            noteGotoOpenLogStore: store
        )
    }

    // MARK: Driving the card

    /// Presses Control-F over `draft` and waits for the task rows.
    func openTasks(over draft: String = "Buy milk", selection: NSRange? = nil) async {
        model.plainDraft = draft
        model.openOrSwitchGoto(anchorSelection: selection)
        await waitForRows(.tasks)
    }

    /// Presses Control-F twice over `draft` and waits for the note rows.
    func openNotes(over draft: String = "Buy milk", selection: NSRange? = nil) async {
        await openTasks(over: draft, selection: selection)
        await switchScope(to: .notes)
    }

    /// Presses Control-F on the open card and waits for the other scope's rows.
    func switchScope(to scope: CaptureGotoScope) async {
        model.openOrSwitchGoto()
        await waitForRows(scope)
    }

    func waitForRows(
        _ scope: CaptureGotoScope,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let model = model
        await waitForGoto(file: file, line: line) {
            model.picker?.source == scope.pickerSource
                && model.picker?.candidates.isEmpty == false
        }
        await model.waitForPickerPresentationForTests(file: file, line: line)
    }

    /// Types `filter` and waits for its rows.
    func filter(_ filter: String) async {
        model.updatePickerFilter(filter)
        await model.waitForPickerPresentationForTests()
    }

    // MARK: Recorded requests

    /// Every recorded Bob command line, oldest first, without the model's own
    /// startup probe, which can land at any time.
    var requests: [String] {
        ((try? String(contentsOf: recordURL, encoding: .utf8)) ?? "")
            .components(separatedBy: "\n")
            .filter { $0.hasPrefix("argv=") && !$0.hasSuffix("-- xx") }
    }

    /// Recorded `--goto` requests that match one of the exact lines above.
    func count(of request: String) -> Int {
        requests.filter { $0 == request }.count
    }

    /// Recorded processes that could have changed the vault.
    var writes: [String] {
        requests.filter { line in
            (line.hasPrefix("argv=capture ") && !line.contains("--dry-run"))
                || line.hasPrefix("argv=capture-task-id")
        }
    }

    // MARK: One-shot markers

    func arm(_ marker: Marker) {
        XCTAssertTrue(
            FileManager.default.createFile(
                atPath: Self.url(of: marker, recordURL: recordURL).path,
                contents: Data()
            )
        )
    }

    /// True once a request has used `marker`.
    func used(_ marker: Marker) -> Bool {
        !FileManager.default.fileExists(
            atPath: Self.url(of: marker, recordURL: recordURL).path
        )
    }

    private static func url(of marker: Marker, recordURL: URL) -> URL {
        URL(fileURLWithPath: recordURL.path + "." + marker.rawValue)
    }

    private static func request(_ scope: String) -> String {
        "argv=capture-complete --all-tasks --goto \(scope) --cursor 0 --format json -- "
    }

    static var fakeBobPath: String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-bob")
            .path
    }
}

/// Polls `condition` on the main actor and fails after `timeout`.
@MainActor
func waitForGoto(
    timeout: TimeInterval = 5,
    file: StaticString = #filePath,
    line: UInt = #line,
    _ condition: @MainActor () -> Bool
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

/// Long enough for a reply delayed by a one-shot marker to land, so a test can
/// prove that it changed nothing.
func waitForLateGotoReply() async {
    try? await Task.sleep(nanoseconds: 500_000_000)
}

/// Collects dispatched Obsidian URLs and panel dismissals.
@MainActor
final class GotoOpenRecorder {
    private(set) var opened: [URL] = []
    private(set) var dismissals = 0
    private var held: [@MainActor (Bool) -> Void] = []

    /// `result` answers every open at once; nil holds the reply for `reply`.
    /// A hosted panel keeps its own dismisser so the test can watch it hide.
    init(on model: CapturePanelModel, result: Bool? = true, hosted: Bool = false) {
        model.taskGotoOpener = { [weak self] url, completion in
            self?.opened.append(url)
            if let result {
                completion(result)
            } else {
                self?.held.append(completion)
            }
        }
        if !hosted {
            model.panelDismisser = { [weak self] in self?.dismissals += 1 }
        }
    }

    func reply(_ success: Bool) {
        let replies = held
        held = []
        for reply in replies {
            reply(success)
        }
    }
}

/// One key-down event for router and controller tests.
func gotoKeyEvent(
    _ keyCode: UInt16,
    modifiers: NSEvent.ModifierFlags = [],
    characters: String = "",
    isRepeat: Bool = false
) -> NSEvent {
    NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: modifiers,
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        characters: characters,
        charactersIgnoringModifiers: characters,
        isARepeat: isRepeat,
        keyCode: keyCode
    )!
}
