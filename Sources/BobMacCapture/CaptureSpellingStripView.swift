import CaptureCore
import SwiftUI

/// The one-row strip between the draft and its preview. The draft keeps the
/// keyboard, so this only shows what the keys do and takes clicks.
@available(macOS 26.0, *)
struct CaptureSpellingStripView: View {
    static let height: CGFloat = 40

    let strip: CaptureSpellingStrip
    let onKey: (CaptureSpellingStripKey) -> Void

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // Fixes go one by one before any word is shortened.
        ViewThatFits(in: .horizontal) {
            row(fixLimit: 3)
            row(fixLimit: 2)
            row(fixLimit: 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, CapturePanelLayout.editorContentPadding)
        .frame(height: Self.height)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .capturePanelWellHairline(cornerRadius: 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Spelling")
    }

    private func row(fixLimit: Int) -> some View {
        HStack(spacing: 10) {
            typo
            if strip.isLearned {
                Text("Learned for every Mac app")
            } else if strip.fixes.isEmpty {
                Text("No suggestions")
                    .foregroundStyle(.secondary)
            } else {
                Text("→")
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                HStack(spacing: 6) {
                    ForEach(strip.shownFixes(limit: fixLimit)) { fix in
                        fixButton(fix)
                    }
                }
            }
            Spacer(minLength: 12)
            learnButton
            if !strip.isLearned {
                Text(strip.position)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(contrast == .increased ? .secondary : .tertiary)
                    .fixedSize()
                    .accessibilityLabel("Typo \(strip.position)")
            }
        }
        .lineLimit(1)
        .truncationMode(.middle)
    }

    private var typo: some View {
        Text(strip.word.text)
            .font(.system(.body, design: .monospaced))
            .strikethrough(strip.fix() != nil)
            .foregroundStyle(.secondary)
            .accessibilityLabel(
                strip.isLearned ? strip.word.text : "\(strip.word.text), possible typo")
    }

    private func fixButton(_ fix: CaptureSpellingStrip.Fix) -> some View {
        Button {
            onKey(.useFix(fix.number))
        } label: {
            HStack(spacing: 8) {
                Text(fix.text)
                    .font(.system(.body, design: .monospaced))
                    .fontWeight(fix.isSelected ? .semibold : .regular)
                SimilarTasksKeycap(text: fix.key)
                    .fixedSize()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background {
                if fix.isSelected {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.accentColor.opacity(contrast == .increased ? 0.34 : 0.2))
                }
            }
            .overlay {
                if fix.isSelected, contrast == .increased {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(fix.text)
        .accessibilityHint("Replaces \(strip.word.text)")
        .accessibilityAddTraits(fix.isSelected ? .isSelected : [])
    }

    private var learnButton: some View {
        Button {
            onKey(.toggleLearned)
        } label: {
            HStack(spacing: 8) {
                Text(strip.isLearned ? "Undo" : "Learn")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                SimilarTasksKeycap(text: "0")
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(
            strip.isLearned
                ? "Take the word back out of the Mac's dictionary"
                : "Add the word to the dictionary that every Mac app uses"
        )
        .accessibilityLabel(
            strip.isLearned ? "Undo learning \(strip.word.text)" : "Learn \(strip.word.text)")
    }
}
