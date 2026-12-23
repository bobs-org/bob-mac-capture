import CaptureCore
import SwiftUI

/// Settings › Snippets: how the last publish ended, with the button its receipt offers.
///
/// The receipt in the capture panel fades or is dismissed. This row keeps it.
@available(macOS 26.0, *)
struct SettingsSnippetPublishRow: View {
    @ObservedObject var publisher: SnippetPublisher

    private var result: CaptureSnippetReceipt? {
        publisher.queue.isRunning ? nil : publisher.queue.lastResult
    }

    var body: some View {
        LabeledContent("Last publish") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(
                    publisher.queue.isRunning
                        ? "Publishing…" : result?.sentence ?? "No snippet saved since launch"
                )
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .help(result?.detail ?? "")
                if let action = result?.action {
                    Button(action.title, action: publisher.pressAction)
                        .fixedSize()
                }
            }
        }
    }
}
