import AppKit
import SwiftUI
import XCTest

@testable import BobMacCapture
@testable import CaptureCore

/// The editor, agenda, and preview wells must stay distinct from the frost, and every
/// top-level Capture card must share one outline that honors Increase Contrast.
@MainActor
final class CapturePanelWellSurfaceTests: XCTestCase {
    private static let opaque: [CapturePanelWell: CapturePanelWellMaterial] = [
        .editor: .regular, .agenda: .thin, .preview: .thin,
    ]
    private static let frosted: [CapturePanelWell: CapturePanelWellMaterial] = [
        .editor: .thick, .agenda: .regular, .preview: .regular,
    ]

    func testEachWellFillsWithTheMaterialItSelects() throws {
        let references = try [CapturePanelWellMaterial.thin, .regular, .thick].map {
            try pixel(of: swatch.background($0.fill))
        }
        XCTAssertNotEqual(references[0], references[1])
        XCTAssertNotEqual(references[1], references[2])

        for well in CapturePanelWell.allCases {
            for (frosted, expected) in [(false, Self.opaque), (true, Self.frosted)] {
                let material = try XCTUnwrap(expected[well])
                XCTAssertEqual(well.material(frosted: frosted), material)
                XCTAssertEqual(
                    try pixel(
                        of: swatch.capturePanelWellBackground(well)
                            .environment(\.capturePanelFrosted, frosted)
                    ),
                    try pixel(of: swatch.background(material.fill)),
                    "\(well.rawValue) frosted=\(frosted)"
                )
            }
            XCTAssertEqual(
                try pixel(of: swatch.capturePanelWellBackground(well)),
                try pixel(of: swatch.background(XCTUnwrap(Self.opaque[well]).fill)),
                "\(well.rawValue) must default to its opaque material"
            )
        }
    }

    func testHostedAgendaAndEditorSwitchMaterialsLive() async throws {
        let model = CapturePanelModel()
        let store = CaptureAgendaStore(
            processClient: BobProcessClient(
                executablePath: fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            vaultRootPath: "/vault",
            today: { "2026-08-28" },
            defaultCenter: NotificationCenter()
        )
        model.agendaStore = store
        store.refresh(reason: .show)
        await waitUntil { model.agendaVisible && model.agendaPlan != nil }

        try await assertLiveSwitch(model: model, wells: [.editor, .agenda])
    }

    func testHostedPreviewSwitchesMaterialsLive() async throws {
        let model = CapturePanelModel()
        model.plainDraft = "buy milk"
        model.previewState = .failed("preview refused")
        XCTAssertTrue(model.previewHasContent)

        try await assertLiveSwitch(model: model, wells: [.editor, .preview])
    }

    func testRenderFixturesKeepTheOpaqueMaterials() async {
        let model = CapturePanelModel()
        model.plainDraft = "buy milk"
        model.previewState = .failed("preview refused")
        model.capturePanelTranslucencyEffective = true
        let recorder = MaterialRecorder()
        let host = hostedPanel(model: model, recorder: recorder, previewMode: true)

        await waitUntil {
            host.layoutSubtreeIfNeeded()
            return recorder.latest[.editor] != nil && recorder.latest[.preview] != nil
        }

        XCTAssertEqual(recorder.latest[.editor], .regular)
        XCTAssertEqual(recorder.latest[.preview], .thin)
        XCTAssertFalse(recorder.seen.contains(.thick))
    }

    func testAppearanceSwitchKeepsTheActiveEditorAndItsSelection() async throws {
        var reduceTransparency = false
        let model = CapturePanelModel()
        let controller = CapturePanelController(
            model: model, reduceTransparency: { reduceTransparency })
        let panel = controller.makePanelIfNeeded()
        defer { panel.orderOut(nil) }
        controller.show()

        let found = await draftEditor(in: panel)
        let editor = try XCTUnwrap(found)
        XCTAssertTrue(panel.makeFirstResponder(editor))
        editor.insertText("keep this range", replacementRange: NSRange(location: 0, length: 0))
        await waitUntil { model.plainDraft == "keep this range" }
        let selection = NSRange(location: 5, length: 4)
        editor.setSelectedRange(selection)

        for (translucentSetting, reduced) in [(false, false), (true, false), (true, true)] {
            reduceTransparency = reduced
            controller.setTranslucentBackgroundEnabled(translucentSetting)
            controller.refreshAccessibilityDisplayOptions()
            XCTAssertEqual(
                model.capturePanelTranslucencyEffective, translucentSetting && !reduced)
            for _ in 0..<5 {
                panel.contentView?.layoutSubtreeIfNeeded()
                try await Task.sleep(nanoseconds: 20_000_000)
            }

            XCTAssertTrue(editor.window === panel)
            XCTAssertTrue(panel.firstResponder === editor)
            XCTAssertEqual(editor.selectedRange(), selection)
            XCTAssertEqual(editor.string, "keep this range")
        }
    }

    func testOutlineStrengthensForEitherSourceOfContrast() {
        for (override, system, expected) in [
            (false, ColorSchemeContrast.standard, 0.08),
            (true, .standard, 0.25),
            (false, .increased, 0.25),
            (true, .increased, 0.25),
        ] {
            XCTAssertEqual(
                CapturePanelWellHairline.opacity(
                    increaseContrast: override, systemContrast: system),
                expected
            )
        }
    }

    func testInsetOutlineMatchesAStrokeBorder() throws {
        let shape = RoundedRectangle(cornerRadius: CapturePanelLayout.pickerCornerRadius)
        for y in 0..<3 {
            XCTAssertEqual(
                try pixel(
                    of: swatch.capturePanelWellHairline(
                        cornerRadius: CapturePanelLayout.pickerCornerRadius, inset: true),
                    row: y
                ),
                try pixel(
                    of: swatch.overlay(
                        shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)),
                    row: y
                ),
                "row \(y)"
            )
        }
    }

    func testEveryTopLevelCardOutlineHonorsIncreaseContrast() throws {
        for (name, card) in try topLevelCards() {
            let standard = try outlineDarkening(of: card)
            let override = try outlineDarkening(
                of: card.environment(\.capturePanelIncreaseContrast, true))
            let system = try outlineDarkening(
                of: card.environment(\._colorSchemeContrast, .increased))

            XCTAssertGreaterThan(standard, 0.02, name)
            XCTAssertGreaterThan(override, standard * 2, name)
            XCTAssertGreaterThan(system, standard * 2, name)
        }
    }

    // MARK: - Hosting

    private final class MaterialRecorder {
        private(set) var latest: [CapturePanelWell: CapturePanelWellMaterial] = [:]
        private(set) var seen: [CapturePanelWellMaterial] = []

        func record(_ well: CapturePanelWell, _ material: CapturePanelWellMaterial) {
            latest[well] = material
            seen.append(material)
        }
    }

    private func hostedPanel(
        model: CapturePanelModel,
        recorder: MaterialRecorder,
        previewMode: Bool = false
    ) -> NSHostingView<some View> {
        let host = NSHostingView(
            rootView: CapturePanelView(model: model, previewMode: previewMode)
                .environment(\.capturePanelWellMaterialProbe) { recorder.record($0, $1) }
        )
        host.frame = NSRect(x: 0, y: 0, width: 760, height: 700)
        return host
    }

    /// Drives the real controller inputs and reads what the mounted wells fill with.
    private func assertLiveSwitch(
        model: CapturePanelModel,
        wells: [CapturePanelWell],
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        var reduceTransparency = false
        let controller = CapturePanelController(
            model: model, reduceTransparency: { reduceTransparency })
        controller.refreshAccessibilityDisplayOptions()
        let recorder = MaterialRecorder()
        let host = hostedPanel(model: model, recorder: recorder)

        func expect(_ expected: [CapturePanelWell: CapturePanelWellMaterial]) async {
            await waitUntil(file: file, line: line) {
                host.layoutSubtreeIfNeeded()
                return wells.allSatisfy { recorder.latest[$0] == expected[$0] }
            }
        }

        await expect(Self.frosted)
        controller.setTranslucentBackgroundEnabled(false)
        await expect(Self.opaque)
        controller.setTranslucentBackgroundEnabled(true)
        await expect(Self.frosted)
        reduceTransparency = true
        controller.refreshAccessibilityDisplayOptions()
        await expect(Self.opaque)
    }

    private func draftEditor(in panel: NSPanel) async -> NSTextView? {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            panel.contentView?.layoutSubtreeIfNeeded()
            if let editor = CapturePanelController.draftEditorTextView(
                panel: panel, cachedEditor: nil, expectedText: "")
            {
                return editor
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return nil
    }

    private func waitUntil(
        timeout: TimeInterval = 10,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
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

    // MARK: - Cards

    private func topLevelCards() throws -> [(name: String, card: AnyView)] {
        let pickerModel = CapturePanelModel()
        pickerModel.installPickerForPreviews(candidates: [])

        let pullInModel = CapturePanelModel()
        let notePull = try notePullFixture()
        pullInModel.installPullInChoiceForPreviews(
            offers: notePull.successors, pullIn: notePull.pullIn, draft: "@sase")
        let pullInChoice = try XCTUnwrap(pullInModel.pullInChoice)

        let inboxChoice = CaptureInboxRouteChoiceState(candidates: [], destinations: [])
        let refParent = CaptureRefParentPickerState(
            draft: "https://example.com/post", items: [], orderedTargets: [])
        let moveChoice = CaptureMoveChoiceState(
            slot: CaptureMoveChoiceSlot(parent: "cash.md", destination: "cash_new.md"))

        return [
            ("picker", AnyView(CapturePickerCard(model: pickerModel))),
            (
                "pull-in",
                AnyView(
                    CapturePullInChoiceCard(
                        model: pullInModel, choice: pullInChoice, previewMode: true))
            ),
            (
                "move",
                AnyView(CaptureMoveChoiceCard(choice: .constant(moveChoice), previewMode: true))
            ),
            (
                "inbox route",
                AnyView(
                    CaptureInboxRouteChoiceCard(
                        model: CapturePanelModel(), choice: inboxChoice, previewMode: true))
            ),
            (
                "ref parent",
                AnyView(
                    CaptureRefParentPickerCard(
                        model: CapturePanelModel(), picker: refParent, previewMode: true))
            ),
            (
                "mail close",
                AnyView(
                    CaptureMailCloseCard(
                        report: CaptureMailCloseReport(title: "Close email task"),
                        message: nil, onConfirm: {}, onOpenGmail: {}, onCancel: {}))
            ),
            ("snippets", AnyView(CaptureSnippetPickerView(model: CapturePanelModel()))),
        ]
    }

    private func notePullFixture() throws -> (
        successors: [TaskCompleteUnblocked], pullIn: CapturePullIn
    ) {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/note-pull-np1.json")
        let response = try JSONDecoder().decode(
            CaptureCommandResponse.self, from: Data(contentsOf: url))
        guard case .success(let success) = response else {
            throw NSError(domain: "CapturePanelWellSurfaceTests", code: 1)
        }
        return (
            try XCTUnwrap(success.notePull).successors,
            try XCTUnwrap(success.pullIn)
        )
    }

    private func fakeBobPath() -> String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-bob")
            .path
    }

    // MARK: - Pixels

    /// The inset between a rendered view and the image edge, in points.
    private static let margin: CGFloat = 20

    private var swatch: some View {
        Color.clear.frame(width: 60, height: 40)
    }

    /// The color `row` pixels below the view's top edge at its horizontal center, or at the
    /// view's own center when `row` is nil.
    private func pixel(of view: some View, row: Int? = nil) throws -> [Double] {
        let scale: CGFloat = 2
        let renderer = ImageRenderer(
            content:
                view
                .padding(Self.margin)
                .background(Color.orange)
                .environment(\.colorScheme, .light)
        )
        renderer.scale = scale
        let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        let y = row.map { Int(Self.margin * scale) + $0 } ?? bitmap.pixelsHigh / 2
        let color = try XCTUnwrap(
            bitmap.colorAt(x: bitmap.pixelsWide / 2, y: y)?.usingColorSpace(.sRGB))
        return [color.redComponent, color.greenComponent, color.blueComponent].map(Double.init)
    }

    /// How much darker the card's top edge is than the fill just inside it. Measured within one
    /// render because system Increase Contrast also makes the material itself more solid.
    private func outlineDarkening(of card: some View) throws -> Double {
        let sized = card.frame(width: 600)
        let edge = luminance(try pixel(of: sized, row: 0))
        let fill = luminance(try pixel(of: sized, row: 3))
        return 1 - edge / fill
    }

    private func luminance(_ rgb: [Double]) -> Double {
        0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]
    }
}
