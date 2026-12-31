import Foundation

/// Bob's report on questions a draft would finish before their answers are
/// filed, and on the answer a draft files, or keeps without a record, with its
/// close. Bob decides what is missing and writes the bullets; the app applies
/// and draws them. The contract is "Answering in a draft" in bob-cli's
/// `docs/questions.md`.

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
    /// The bullet that closes the question without a record. Nil when Bob
    /// would refuse that, and from an older Bob.
    public let declineEdit: CaptureQuestionDraftEdit?

    public init(
        questions: [CaptureUnfiledQuestion] = [],
        form: CaptureQuestionForm? = nil,
        formError: CaptureQuestionFormError? = nil,
        draftEdit: CaptureQuestionDraftEdit? = nil,
        declineEdit: CaptureQuestionDraftEdit? = nil
    ) {
        self.questions = questions
        self.form = form
        self.formError = formError
        self.draftEdit = draftEdit
        self.declineEdit = declineEdit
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
        declineEdit = try? container.decodeIfPresent(
            CaptureQuestionDraftEdit.self, forKey: .declineEdit)
    }

    private enum CodingKeys: String, CodingKey {
        case questions
        case form
        case formError = "form_error"
        case draftEdit = "draft_edit"
        case declineEdit = "decline_edit"
    }

    /// The answer the banner has to show, because No record would keep it and
    /// the draft did not write it.
    public var answerToRead: CaptureQuestionForm.Answer? {
        guard declineEdit != nil, let answer = form?.answer, answer.source != .input else {
            return nil
        }
        return answer
    }

    /// True when the caret lands on an empty root, so the roots are worth
    /// listing at once.
    public var opensRootMenu: Bool {
        form?.missing.first == .root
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
    /// Bob will not decline a record that exists.
    public static let answerFiledCode = "answer_filed"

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

    /// True when the edit fits this draft and changes it. An edit that adds
    /// nothing would leave a draft that still files its answer.
    public func changes(_ draft: String) -> Bool {
        applied(to: draft).map { !$0.utf8.elementsEqual(draft.utf8) } ?? false
    }
}

/// The filing form Obsidian's Answer Card shows too.
public struct CaptureQuestionForm: Codable, Equatable, Sendable {
    /// What a filing can miss, in the order of the draft's bullets.
    public enum Missing: String, Codable, Sendable {
        case answer
        case root
        case title
    }

    /// Where the text of the answer came from.
    public enum AnswerSource: String, Codable, Sendable {
        /// The draft wrote it.
        case input
        case task
        case record
    }

    public struct Answer: Codable, Equatable, Sendable {
        public let text: String
        /// Nil when Bob names a source this app does not know.
        public let source: AnswerSource?
        public let details: [Detail]

        public init(text: String, source: AnswerSource? = nil, details: [Detail] = []) {
            self.text = text
            self.source = source
            self.details = details
        }

        /// True when both say the same, wherever Bob took them from.
        public func readsLike(_ other: Answer?) -> Bool {
            text == other?.text && details == other?.details
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            text = try container.decode(String.self, forKey: .text)
            source = try? container.decodeIfPresent(AnswerSource.self, forKey: .source)
            details =
                (try? container.decode(CaptureLossyArray<Detail>.self, forKey: .details))?
                .values ?? []
        }

        private enum CodingKeys: String, CodingKey {
            case text
            case source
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

    /// The area or root project the answer is filed under.
    public struct Root: Codable, Equatable, Sendable {
        /// Where Bob took the root from.
        public enum Source: String, Codable, Sendable {
            case input
            case record
            case task
        }

        public let link: String
        public let note: String
        public let title: String
        public let source: Source?

        public init(link: String, note: String, title: String, source: Source? = nil) {
            self.link = link
            self.note = note
            self.title = title
            self.source = source
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            link = try container.decode(String.self, forKey: .link)
            note = (try? container.decodeIfPresent(String.self, forKey: .note)) ?? ""
            title = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? link
            source = try? container.decodeIfPresent(Source.self, forKey: .source)
        }

        private enum CodingKeys: String, CodingKey {
            case link
            case note
            case title
            case source
        }
    }

    /// One root a filing can name.
    public struct OfferedRoot: Codable, Equatable, Sendable {
        public let link: String
        public let title: String
        /// `area` or `project`.
        public let kind: String
        /// The title of the nearest area. Nil when none is above it.
        public let area: String?
        /// How many records it already has.
        public let records: Int

        public init(
            link: String, title: String, kind: String = "area", area: String? = nil,
            records: Int = 0
        ) {
            self.link = link
            self.title = title
            self.kind = kind
            self.area = area
            self.records = records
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
    /// The root this filing uses. Nil when one has to be named.
    public let root: Root?
    /// Why the task's own root cannot be used, in Bob's words.
    public let rootProblem: String?
    /// Every open root, in Bob's order.
    public let roots: [OfferedRoot]
    public let record: Record?

    public init(
        missing: [Missing] = [], answer: Answer? = nil, root: Root? = nil,
        rootProblem: String? = nil, roots: [OfferedRoot] = [], record: Record? = nil
    ) {
        self.missing = missing
        self.answer = answer
        self.root = root
        self.rootProblem = rootProblem
        self.roots = roots
        self.record = record
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        missing =
            (try? container.decode(CaptureLossyArray<Missing>.self, forKey: .missing))?
            .values ?? []
        answer = try? container.decodeIfPresent(Answer.self, forKey: .answer)
        root = try? container.decodeIfPresent(Root.self, forKey: .root)
        rootProblem = try? container.decodeIfPresent(String.self, forKey: .rootProblem)
        roots =
            (try? container.decode(CaptureLossyArray<OfferedRoot>.self, forKey: .roots))?
            .values ?? []
        record = try? container.decodeIfPresent(Record.self, forKey: .record)
    }

    private enum CodingKeys: String, CodingKey {
        case missing
        case answer
        case root
        case rootProblem = "root_problem"
        case roots
        case record
    }
}

/// `question_filed`: the answer a draft files with its close. A dry run and
/// the real run report the same object.
public struct CaptureQuestionFiled: Codable, Equatable, Sendable {
    /// `filed`, `updated`, or `unchanged`.
    public let action: String
    public let form: CaptureQuestionForm
    /// The bullet that closes the question without a record instead. Nil when
    /// Bob would refuse that, and from an older Bob.
    public let declineEdit: CaptureQuestionDraftEdit?

    public init(
        action: String, form: CaptureQuestionForm, declineEdit: CaptureQuestionDraftEdit? = nil
    ) {
        self.action = action
        self.form = form
        self.declineEdit = declineEdit
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        action = try container.decode(String.self, forKey: .action)
        form = try container.decode(CaptureQuestionForm.self, forKey: .form)
        declineEdit = try? container.decodeIfPresent(
            CaptureQuestionDraftEdit.self, forKey: .declineEdit)
    }

    private enum CodingKeys: String, CodingKey {
        case action
        case form
        case declineEdit = "decline_edit"
    }

    /// The draft did not write this answer, so someone has to see it before it
    /// is filed. An answer without a known source counts too.
    public var answerIsFromElsewhere: Bool {
        form.answer?.source != .input
    }
}

/// `question_declined`: the draft closes the question without a record. A dry
/// run and the real run report the same object.
public struct CaptureQuestionDeclined: Codable, Equatable, Sendable {
    /// `declined`, or `unchanged` when the task already says so.
    public let action: String
    /// The answer that stays on the task. Nil when there is none.
    public let answer: CaptureQuestionForm.Answer?

    public init(action: String, answer: CaptureQuestionForm.Answer? = nil) {
        self.action = action
        self.answer = answer
    }

    /// The draft did not write this answer, so someone has to see it before
    /// the question closes. Without an answer there is nothing to read.
    public var answerIsFromElsewhere: Bool {
        answer.map { $0.source != .input } ?? false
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
