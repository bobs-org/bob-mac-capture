import CaptureCore
import SwiftUI

/// Preview banner for a question Bob will not finish yet. It names what is
/// missing and what Return does about it.
struct CaptureQuestionCloseBanner: View {
    let question: CaptureQuestionClosePresentation

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "questionmark.circle")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: question.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(2)
                if !question.detail.isEmpty {
                    Text(verbatim: question.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(question.accessibilityLabel)
    }
}

/// The record a question's answer files, drawn from Bob's form.
@available(macOS 26.0, *)
struct CaptureQuestionRecordCard: View {
    let record: CaptureQuestionRecordPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: record.heading)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: record.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(2)
                Text(verbatim: record.path)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(record.accessibilityLabel)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(record.properties, id: \.key) { property in
                    RecordNotePropertyRow(property: property)
                }
            }
            if !record.details.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(record.details.enumerated()), id: \.offset) { _, detail in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("•")
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            Text(verbatim: detail.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.callout)
                        .padding(.leading, CGFloat(max(detail.depth, 1) - 1) * 14)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Notes")
            }
            if !record.markdown.isEmpty {
                CaptureNoteMarkdownDisclosure(
                    markdown: record.markdown, identifierPrefix: "question-record")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}
