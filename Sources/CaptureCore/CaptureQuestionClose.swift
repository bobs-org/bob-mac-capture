import Foundation

/// Bob's report on questions a draft would finish before their answers are
/// filed, and on the answer a draft files with its close. Bob decides what is
/// missing and writes the bullets; the app applies and draws them. The
/// contract is "Answering in a draft" in bob-cli's `docs/questions.md`.

/// `question_close` on a dry run that a real run would refuse, and on that
/// refusal. Older Bob omits it, and malformed parts degrade one by one.
public struct CaptureQuestionCloseReport: Codable, Equatable, Sendable {
    /// The code of a real run Bob refused because an answer is not filed.
    public static let requiredCode = "question_answer_required"

    public let questions: [CaptureUnfiledQuestion]
    /// What filing still needs, when exactly one question waits.
    public let form: CaptureQuestionForm?
    public let formError: CaptureQuestionFormError?
    /// The bullets to add to the draft. Nil when Bob has no edit to offer.
    public let draftEdit: CaptureQuestionDraftEdit?

    public init(
        questions: [CaptureUnfiledQuestion] = [],
        form: CaptureQuestionForm? = nil,
        formError: CaptureQuestionFormError? = nil,
        draftEdit: CaptureQuestionDraftEdit? = nil
    ) {
        self.questions = questions
        self.form = form
        self.formError = formError
        self.draftEdit = draftEdit
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        questions =
            (try? container.decode(
                CaptureLossyArray<CaptureUnfiledQuestion>.self, forKey: .questions
            ))?.values ?? []
        form = try? container.decodeIfPresent(CaptureQuestionForm.self, forKey: .form)
        formError = try? container.decodeIfPresent(
            CaptureQuestionFormError.self, forKey: .formError)
        draftEdit = try? container.decodeIfPresent(
            CaptureQuestionDraftEdit.self, forKey: .draftEdit)
    }

    private enum CodingKeys: String, CodingKey {
        case questions
        case form
        case formError = "form_error"
        case draftEdit = "draft_edit"
    }

    /// True when the caret lands on a topic with nothing filled in, so the
    /// album's topics are worth listing at once.
    public var opensTopicMenu: Bool {
        guard let form, form.missing.first == .topic else { return false }
        return !form.topics.contains(where: \.isDefault)
    }
}

/// One question whose answer is not filed.
public struct CaptureUnfiledQuestion: Codable, Equatable, Sendable {
    public let title: String
    public let note: String

    public init(title: String, note: String = "") {
        self.title = title
        self.note = note
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        note = (try? container.decodeIfPresent(String.self, forKey: .note)) ?? ""
    }

    private enum CodingKeys: String, CodingKey {
        case title
        case note
    }
}

/// Why Bob has no form for the question.
public struct CaptureQuestionFormError: Codable, Equatable, Sendable {
    public let code: String?
    public let message: String

    public init(code: String? = nil, message: String) {
        self.code = code
        self.message = message
    }
}

/// One change to the draft, in UTF-8 byte offsets. It is no rewrite hint: it
/// changes what the draft says, so it is applied only when the user asks.
public struct CaptureQuestionDraftEdit: Codable, Equatable, Sendable {
    public let replacementRange: CaptureRange
    public let replacement: String
    /// The caret, as an offset into the draft after the edit.
    public let cursorAfter: Int

    public init(replacementRange: CaptureRange, replacement: String, cursorAfter: Int) {
        self.replacementRange = replacementRange
        self.replacement = replacement
        self.cursorAfter = cursorAfter
    }

    private enum CodingKeys: String, CodingKey {
        case replacementRange = "replacement_range"
        case replacement
        case cursorAfter = "cursor_after"
    }

    /// The draft after this edit. Nil when the range or the caret is not on a
    /// character boundary, so a draft the edit was not made for stays as it is.
    public func applied(to draft: String) -> String? {
        guard let range = stringRange(in: draft, byteRange: replacementRange) else {
            return nil
        }
        var text = draft
        text.replaceSubrange(range, with: replacement)
        guard stringRange(in: text, start: cursorAfter, end: cursorAfter) != nil else {
            return nil
        }
        return text
    }
}

/// The filing form Obsidian's Answer Card shows too.
public struct CaptureQuestionForm: Codable, Equatable, Sendable {
    /// What a filing can miss, in the order of the draft's bullets.
    public enum Missing: String, Codable, Sendable {
        case answer
        case topic
        case topicDescription = "topic_description"
        case title
    }

    public struct Answer: Codable, Equatable, Sendable {
        public let text: String
        public let details: [Detail]

        public init(text: String, details: [Detail] = []) {
            self.text = text
            self.details = details
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            text = try container.decode(String.self, forKey: .text)
            details =
                (try? container.decode(CaptureLossyArray<Detail>.self, forKey: .details))?
                .values ?? []
        }

        private enum CodingKeys: String, CodingKey {
            case text
            case details
        }
    }

    /// One line beneath the answer. `depth` starts at 1.
    public struct Detail: Codable, Equatable, Sendable {
        public let depth: Int
        public let text: String

        public init(depth: Int = 1, text: String) {
            self.depth = depth
            self.text = text
        }
    }

    public struct Area: Codable, Equatable, Sendable {
        public let title: String

        public init(title: String) {
            self.title = title
        }
    }

    public struct Topic: Codable, Equatable, Sendable {
        public let key: String
        public let label: String
        public let area: Area?
        /// This filing creates the topic.
        public let isNew: Bool
        /// Bob filled this one in for a question of its area.
        public let isDefault: Bool

        public init(
            key: String, label: String, area: Area? = nil,
            isNew: Bool = false, isDefault: Bool = false
        ) {
            self.key = key
            self.label = label
            self.area = area
            self.isNew = isNew
            self.isDefault = isDefault
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            key = try container.decode(String.self, forKey: .key)
            label = (try? container.decodeIfPresent(String.self, forKey: .label)) ?? key
            area = try? container.decodeIfPresent(Area.self, forKey: .area)
            isNew = (try? container.decodeIfPresent(Bool.self, forKey: .isNew)) ?? false
            isDefault = (try? container.decodeIfPresent(Bool.self, forKey: .isDefault)) ?? false
        }

        private enum CodingKeys: String, CodingKey {
            case key
            case label
            case area
            case isNew = "new"
            case isDefault = "default"
        }
    }

    public struct Record: Codable, Equatable, Sendable {
        public let title: String
        /// Nil while an unrelated note, `takenBy`, has the filename.
        public let path: String?
        public let takenBy: String?
        /// The whole record, once nothing is missing.
        public let markdown: String?

        public init(
            title: String, path: String? = nil, takenBy: String? = nil, markdown: String? = nil
        ) {
            self.title = title
            self.path = path
            self.takenBy = takenBy
            self.markdown = markdown
        }

        private enum CodingKeys: String, CodingKey {
            case title
            case path
            case takenBy = "taken_by"
            case markdown
        }
    }

    public let missing: [Missing]
    public let answer: Answer?
    /// The topic this filing uses.
    public let topic: Topic?
    /// Every topic the album has.
    public let topics: [Topic]
    public let record: Record?

    public init(
        missing: [Missing] = [], answer: Answer? = nil, topic: Topic? = nil,
        topics: [Topic] = [], record: Record? = nil
    ) {
        self.missing = missing
        self.answer = answer
        self.topic = topic
        self.topics = topics
        self.record = record
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        missing =
            (try? container.decode(CaptureLossyArray<Missing>.self, forKey: .missing))?
            .values ?? []
        answer = try? container.decodeIfPresent(Answer.self, forKey: .answer)
        topic = try? container.decodeIfPresent(Topic.self, forKey: .topic)
        topics =
            (try? container.decode(CaptureLossyArray<Topic>.self, forKey: .topics))?
            .values ?? []
        record = try? container.decodeIfPresent(Record.self, forKey: .record)
    }

    private enum CodingKeys: String, CodingKey {
        case missing
        case answer
        case topic
        case topics
        case record
    }
}

/// `question_filed`: the answer a draft files with its close. A dry run and
/// the real run report the same object.
public struct CaptureQuestionFiled: Codable, Equatable, Sendable {
    /// `filed`, `updated`, or `unchanged`.
    public let action: String
    public let form: CaptureQuestionForm

    public init(action: String, form: CaptureQuestionForm) {
        self.action = action
        self.form = form
    }
}

/// Additive `answer: {text}` on the preview line that holds a task's answer.
/// The A mark replaces the row's list marker and emoji, and `text` is the
/// rest of the row. An invalid object is dropped by its line, which then
/// draws as it did for an older Bob.
public struct CaptureAnswerAnnotation: Codable, Hashable, Sendable {
    public let text: String

    public init(text: String) {
        self.text = text
    }
}
