import Foundation

/// The preview banner for a question Bob will not finish yet: what it needs,
/// and what Return does about it.
public struct CaptureQuestionClosePresentation: Equatable, Sendable {
    public let title: String
    public let detail: String
    /// The footer's verb while Return edits the draft. Nil when Bob sent no
    /// edit, because Return then submits and Bob refuses.
    public let primaryActionTitle: String?
    /// The status once Return has made the edit.
    public let nextStep: String
    /// The answer No record would keep, when the draft did not write it.
    public let answer: CaptureQuestionForm.Answer?

    public init(report: CaptureQuestionCloseReport) {
        let missing = report.form?.missing ?? []
        answer = report.answerToRead
        if report.questions.count > 1 {
            title = "\(report.questions.count) questions need their answers filed first"
        } else if report.formError?.code == CaptureQuestionFormError.answerFiledCode {
            title = "This question already has a record"
        } else if missing.isEmpty {
            title = "This question needs its answer filed first"
        } else {
            title = "This question needs \(Self.list(missing.map(Self.name)))"
        }
        if let edit = report.draftEdit {
            let taken = missing.contains(.title) ? report.form?.record?.takenBy : nil
            let rootProblem = missing.contains(.root) ? report.form?.rootProblem : nil
            let action =
                edit.replacement.isEmpty
                ? "Return moves to the empty field" : "Return adds it to the draft"
            detail = [rootProblem, taken.map { "\($0) has its filename" }, action]
                .compactMap { $0 }.joined(separator: " · ")
            primaryActionTitle = "Fill In"
        } else {
            let titles = report.questions.map(\.title).joined(separator: " · ")
            detail = [titles, report.formError?.message ?? ""]
                .filter { !$0.isEmpty }.joined(separator: " — ")
            primaryActionTitle = nil
        }
        nextStep =
            switch missing.first {
            case .answer: "Write the answer, then press Return"
            case .root: "Choose a root, then press Return"
            case .title: "Write another title, then press Return"
            case nil: title
            }
    }

    public var accessibilityLabel: String {
        detail.isEmpty ? title : "\(title). \(detail)"
    }

    private static func name(_ missing: CaptureQuestionForm.Missing) -> String {
        switch missing {
        case .answer: "an answer"
        case .root: "a root"
        case .title: "another title"
        }
    }

    /// `a`, `a and b`, `a, b, and c`.
    private static func list(_ names: [String]) -> String {
        guard names.count > 2, let last = names.last else {
            return names.joined(separator: " and ")
        }
        return names.dropLast().joined(separator: ", ") + ", and " + last
    }
}

/// No record: the words of the choice, and the card for a question that closes
/// without one.
public struct CaptureQuestionDeclinedPresentation: Equatable, Sendable {
    public static let actionTitle = "No record"
    public static let actionKeys = "⌃D"
    public static let actionAccessibilityLabel = "Close without a record"
    public static let actionAccessibilityHint = "Control-D"
    /// The status when Bob does not confirm the choice and gives no reason.
    public static let refusedStatus =
        "Bob can't close this without a record, so nothing was captured"

    public let title = "Closes without a record"
    /// Bob's answer text, or what the card says when there is none.
    public let answer: String
    public let hasAnswer: Bool
    public let details: [CaptureQuestionForm.Detail]

    public init(declined: CaptureQuestionDeclined) {
        let text = declined.answer?.text ?? ""
        hasAnswer = !text.isEmpty
        answer = hasAnswer ? text : "No answer"
        details = declined.answer?.details ?? []
    }

    public var accessibilityLabel: String {
        hasAnswer ? "\(title). Answer: \(answer)" : "\(title). \(answer)"
    }
}

/// The record a draft files for a question it finishes, ready to draw.
public struct CaptureQuestionRecordPresentation: Equatable, Sendable {
    /// The status when Return stops at an answer the draft did not write.
    public static let readFirstStatus = "Read the answer, then press Return"
    /// The status when Return stops because Bob could not preview the draft.
    public static let noPreviewStatus =
        "Bob couldn't show this draft, so nothing was captured"

    public let heading: String
    public let title: String
    public let path: String
    public let properties: [CaptureNoteFileProperty]
    /// The answer's details, which become notes of the record.
    public let details: [CaptureQuestionForm.Detail]
    /// Bob's exact record text. Empty when Bob sent none.
    public let markdown: String

    /// Nil when Bob did not say where the record goes.
    public init?(filed: CaptureQuestionFiled) {
        let form = filed.form
        guard let record = form.record, let path = record.path, !path.isEmpty else {
            return nil
        }
        heading =
            switch filed.action {
            case "updated": "Updated question record"
            case "unchanged": "Question record, already filed"
            default: "New question record"
            }
        title = record.title
        self.path = path
        properties = [
            ("root", "Root", form.root?.title),
            ("answer", "Answer", form.answer?.text),
        ].compactMap { key, label, display in
            display.map { CaptureNoteFileProperty(key: key, label: label, display: $0) }
        }
        details = form.answer?.details ?? []
        markdown = record.markdown ?? ""
    }

    public var accessibilityLabel: String {
        "\(heading). \(title). Path \(path)"
    }
}
