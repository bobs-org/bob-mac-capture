import CaptureCore
import SwiftUI

/// No record, as a preview offers it. It keeps its place while a newer draft
/// is on its way to Bob, but only the draft Bob made it for can use it.
struct CaptureQuestionDecline {
    let isEnabled: Bool
    let perform: @MainActor () -> Void
}

@available(macOS 26.0, *)
private struct CaptureQuestionDeclineButton: View {
    let decline: CaptureQuestionDecline

    var body: some View {
        Button(action: decline.perform) {
            HStack(spacing: 4) {
                Text(CaptureQuestionDeclinedPresentation.actionTitle)
                    .font(.caption)
                CaptureKeycap(keys: CaptureQuestionDeclinedPresentation.actionKeys)
            }
        }
        .controlSize(.small)
        .focusable(false)
        .fixedSize()
        .disabled(!decline.isEnabled)
        .opacity(decline.isEnabled ? 1 : 0)
        .help(CaptureQuestionDeclinedPresentation.actionAccessibilityLabel)
        .accessibilityHidden(!decline.isEnabled)
        .accessibilityLabel(CaptureQuestionDeclinedPresentation.actionAccessibilityLabel)
        .accessibilityHint(CaptureQuestionDeclinedPresentation.actionAccessibilityHint)
        .accessibilityIdentifier("question-no-record")
    }
}

/// The notes under an answer, at their depths.
private struct CaptureQuestionDetails: View {
    let details: [CaptureQuestionForm.Detail]

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(details.enumerated()), id: \.offset) { _, detail in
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
}

/// The frame both question banners share.
private struct CaptureQuestionBannerFrame<Content: View>: View {
    let systemImage: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .accessibilityElement(children: .contain)
    }
}

/// Preview banner for a question Bob will not finish yet. It names what is
/// missing and what Return does about it, and offers No record beside it.
@available(macOS 26.0, *)
struct CaptureQuestionCloseBanner: View {
    let question: CaptureQuestionClosePresentation
    var decline: CaptureQuestionDecline? = nil

    var body: some View {
        CaptureQuestionBannerFrame(systemImage: "questionmark.circle") {
            VStack(alignment: .leading, spacing: 4) {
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
                .accessibilityElement(children: .combine)
                .accessibilityLabel(question.accessibilityLabel)
                if let answer = question.answer {
                    Text(verbatim: answer.text)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("Answer: \(answer.text)")
                    if !answer.details.isEmpty {
                        CaptureQuestionDetails(details: answer.details)
                    }
                }
            }
            Spacer(minLength: 4)
            if let decline {
                CaptureQuestionDeclineButton(decline: decline)
            }
        }
    }
}

/// Preview banner for a question that closes without a record.
struct CaptureQuestionDeclinedBanner: View {
    let question: CaptureQuestionDeclinedPresentation

    var body: some View {
        CaptureQuestionBannerFrame(systemImage: "checkmark.circle") {
            VStack(alignment: .leading, spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: question.title)
                        .font(.callout.weight(.semibold))
                    Text(verbatim: question.answer)
                        .font(.callout)
                        .foregroundStyle(question.hasAnswer ? .primary : .secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(question.accessibilityLabel)
                if !question.details.isEmpty {
                    CaptureQuestionDetails(details: question.details)
                }
            }
        }
    }
}

/// The record a question's answer files, drawn from Bob's form.
@available(macOS 26.0, *)
struct CaptureQuestionRecordCard: View {
    let record: CaptureQuestionRecordPresentation
    var decline: CaptureQuestionDecline? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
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
                if let decline {
                    Spacer(minLength: 4)
                    CaptureQuestionDeclineButton(decline: decline)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(record.properties, id: \.key) { property in
                    RecordNotePropertyRow(property: property)
                }
            }
            if !record.details.isEmpty {
                CaptureQuestionDetails(details: record.details)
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
