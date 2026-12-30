import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Rendered review of the agent beside a task's title: at rest, and while the
/// filter names it. Rows come from bob's recorded replies, so one title is
/// 250 characters and the first match is the selected row.
@MainActor
final class CaptureAgentMatchDesignTests: XCTestCase {
    private struct Replies: Decodable {
        struct Picker: Decodable {
            let candidates: [CaptureCompletionCandidate]
        }
        struct Move: Decodable {
            let moveChoice: CaptureMoveChoice

            enum CodingKeys: String, CodingKey {
                case moveChoice = "move_choice"
            }
        }
        let wikilink: Picker
        let moveCard: Move

        enum CodingKeys: String, CodingKey {
            case wikilink
            case moveCard = "move_choice"
        }
    }

    static let looks: [(name: String, appearance: NSAppearance.Name)] = [
        ("standard", .aqua), ("standard", .darkAqua),
        ("contrast", .accessibilityHighContrastAqua),
        ("contrast", .accessibilityHighContrastDarkAqua),
    ]

    private func replies() throws -> Replies {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/agent-ids-replies.json")
        return try JSONDecoder().decode(Replies.self, from: Data(contentsOf: url))
    }

    @available(macOS 26.0, *)
    func testRenderAgentRows() throws {
        let replies = try replies()
        for (name, filter) in [("rest", ""), ("match", "sase-281"), ("child", "sase-281.1 work")] {
            for look in Self.looks {
                let model = CapturePanelModel()
                model.installWikilinkTaskPickerForPreviews(
                    candidates: replies.wikilink.candidates, filter: filter)
                try RenderFixtureWriter.writeHosted(
                    CapturePickerCard(model: model).frame(width: 620),
                    name: "capture-picker-agent-\(name)-\(look.name)",
                    size: CGSize(width: 620, height: 520),
                    appearance: look.appearance)
            }
        }
    }

    @available(macOS 26.0, *)
    func testRenderAgentRowsOnTheMoveCard() throws {
        let slot = try XCTUnwrap(replies().moveCard.moveChoice.slots.first)
        for look in Self.looks {
            var choice = CaptureMoveChoiceState(slot: slot)
            choice.updateFilter("sase-281")
            try RenderFixtureWriter.writeHosted(
                AgentMoveCardHost(choice: choice).frame(width: 640),
                name: "capture-move-agent-match-\(look.name)",
                size: CGSize(width: 640, height: 520),
                appearance: look.appearance)
        }
    }
}

@available(macOS 26.0, *)
struct AgentMoveCardHost: View {
    @State var choice: CaptureMoveChoiceState

    var body: some View {
        CaptureMoveChoiceCard(
            choice: $choice,
            todayBadge: TodayBadgePresentation(count: 9, cap: 10),
            previewMode: true
        )
    }
}
