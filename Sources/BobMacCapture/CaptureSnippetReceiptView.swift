import CaptureCore
import SwiftUI

extension CaptureSnippetReceipt {
    /// The sentence as the footer shows it. VoiceOver reads the sentence alone.
    var line: String { "⇥ \(sentence)" }
}

/// A receipt that stays: a held or failed publish, with the button that settles it.
///
/// It has a footer line of its own. A receipt that fades takes the status text's place
/// instead, so that the panel never changes its height under a draft being typed.
@available(macOS 26.0, *)
struct CaptureSnippetReceiptView: View {
    let receipt: CaptureSnippetReceipt
    let onAction: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(receipt.line)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .help(receipt.detail ?? receipt.sentence)
                .accessibilityLabel(receipt.sentence)
            if let action = receipt.action {
                Button(action.title, action: onAction)
                    .controlSize(.small)
                    .fixedSize()
            }
            Spacer(minLength: 8)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Dismiss")
            .accessibilityLabel("Dismiss")
        }
        .font(.callout)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Snippet receipt")
    }
}
