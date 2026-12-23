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

    public init(report: CaptureQuestionCloseReport) {
        let missing = report.form?.missing ?? []
        if report.questions.count > 1 {
            title = "\(report.questions.count) questions need their answers filed first"
        } else if missing.isEmpty {
            title = "This question needs its answer filed first"
        } else {
            title = "This question needs \(Self.list(missing.map(Self.name)))"
        }
        if let edit = report.draftEdit {
            let taken = missing.contains(.title) ? report.form?.record?.takenBy : nil
            let action =
                edit.replacement.isEmpty
                ? "Return moves to the empty field" : "Return adds it to the draft"
            detail = [taken.map { "\($0) has its filename" }, action]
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
            case .topic where report.opensTopicMenu: "Choose a topic, then press Return"
            case .topic: "Check the topic, then press Return"
            case .topicDescription: "Describe the new topic, then press Return"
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
        case .topic: "a topic"
        case .topicDescription: "a sentence about its new topic"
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

/// The record a draft files for a question it finishes, ready to draw.
public struct CaptureQuestionRecordPresentation: Equatable, Sendable {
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
        let topic = form.topic.map { $0.isNew ? "\($0.label) · new topic" : $0.label }
        properties = [
            ("topic", "Topic", topic),
            ("area", "Area", form.topic?.area?.title),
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
