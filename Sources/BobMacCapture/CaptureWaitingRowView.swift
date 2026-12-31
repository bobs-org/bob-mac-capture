import SwiftUI

/// The captures that wait while one of them is alone in the editor.
struct CaptureWaitingRow: Equatable {
    let count: Int
    /// How each waiting capture starts, when Bob had read the whole draft.
    let words: [String]
    /// Whether the next Escape brings the others back.
    let escapeRejoins: Bool

    var title: String { "\(count) more waiting" }
    var preview: String { words.joined(separator: " · ") }

    /// The first words of one capture's text. Nil when it has none.
    static func firstWords(of body: String) -> String? {
        let line = body.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        guard var words = line else { return nil }
        if words.hasPrefix("- ") { words.removeFirst(2) }
        guard words.count > 32 else { return words }
        let cut = words.prefix(32)
        let end = cut.lastIndex(of: " ") ?? cut.endIndex
        return cut[..<end].trimmingCharacters(in: .whitespaces) + "…"
    }
}

/// One quiet line between the draft and its preview or card.
@available(macOS 26.0, *)
struct CaptureWaitingRowView: View {
    static let height: CGFloat = 28

    let row: CaptureWaitingRow
    let onBack: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "tray")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(row.title)
                    .fixedSize()
                if !row.words.isEmpty {
                    Text("· \(row.preview)")
                        .foregroundStyle(.secondary)
                        .truncationMode(.tail)
                        .accessibilityLabel(row.preview)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            if row.escapeRejoins {
                Button(action: onBack) {
                    HStack(spacing: 8) {
                        SimilarTasksKeycap(text: "esc")
                        Text("Back to all")
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help("Puts this capture back between the others.")
                .accessibilityLabel("Back to all captures")
            }
        }
        .font(.callout)
        .lineLimit(1)
        .padding(.horizontal, CapturePanelLayout.editorContentPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Self.height)
    }
}
