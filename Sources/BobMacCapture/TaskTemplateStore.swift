import CaptureCore
import Combine
import Foundation

/// A named template that was picked on the open Control-T shelf.
struct TaskTemplatePick: Equatable {
    enum Answer: Equatable {
        /// Bob has not answered yet. A Return pressed meanwhile waits for it.
        case awaited(returnWaits: Bool)
        /// Every task exists. The place is that of the last one.
        case alreadyAdded(CaptureTaskTemplatePlace?)
    }

    let template: CaptureTaskTemplate
    var answer: Answer

    /// `Week review · already added · ⏎ opens it`, once Bob said so.
    var notice: String? {
        guard case .alreadyAdded(let place) = answer else {
            return nil
        }
        return "\(template.name) · already added" + (place == nil ? "" : " · ⏎ opens it")
    }
}

/// In-memory copy of the named templates in Bob's config, for the Control-T
/// shelf. One refresh is in flight at a time; a trigger during a refresh
/// schedules exactly one follow-up. The last good list is kept on failure.
@MainActor
final class TaskTemplateStore: ObservableObject {
    @Published private(set) var templates: [CaptureTaskTemplate] = []
    /// Why the list may be missing or old, or nil after a good refresh.
    private(set) var notice: String?

    var processClient: BobProcessClient? {
        didSet {
            guard processClient !== oldValue else {
                return
            }
            generation &+= 1
            isRefreshing = false
            needsFollowUp = false
            newerAnswers = [:]
        }
    }

    private var generation: UInt64 = 0
    private var isRefreshing = false
    private var needsFollowUp = false
    /// Answers about one template that came while a list was being read, by ID.
    /// That list may be older than they are, so it must not replace them.
    private var newerAnswers: [String: CaptureTaskTemplate] = [:]

    init(processClient: BobProcessClient? = nil) {
        self.processClient = processClient
    }

    func refresh() {
        guard let processClient else {
            return
        }
        guard !isRefreshing else {
            needsFollowUp = true
            return
        }
        isRefreshing = true
        let generation = self.generation
        Task { [weak self] in
            let token = CaptureSignpost.begin(CaptureSignpost.taskTemplatesRefresh)
            let result: Result<CaptureTaskTemplatesResponse, Error>
            do {
                result = .success(try await processClient.taskTemplates())
            } catch {
                result = .failure(error)
            }
            CaptureSignpost.end(token)
            self?.finish(result, generation: generation)
        }
    }

    /// Takes over a newer answer about one template, so that its row agrees
    /// with what Bob just said.
    func update(_ template: CaptureTaskTemplate) {
        if isRefreshing {
            newerAnswers[template.id] = template
        }
        guard let index = templates.firstIndex(where: { $0.id == template.id }),
            templates[index] != template
        else {
            return
        }
        templates[index] = template
    }

    func replaceCacheForTests(templates: [CaptureTaskTemplate]) {
        self.templates = templates
    }

    private func finish(
        _ result: Result<CaptureTaskTemplatesResponse, Error>, generation: UInt64
    ) {
        guard generation == self.generation else {
            return
        }
        switch result {
        case .success(let response) where response.ok:
            show(response.templates.map { newerAnswers[$0.id] ?? $0 })
            notice = nil
        case .success(let response):
            notice = response.error
        case .failure(BobClientError.unsupportedCommand):
            show([])
            notice = "Update bob to use named templates"
        case .failure(let error):
            notice = String(describing: error)
        }
        isRefreshing = false
        newerAnswers = [:]
        if needsFollowUp {
            needsFollowUp = false
            refresh()
        }
    }

    private func show(_ templates: [CaptureTaskTemplate]) {
        if self.templates != templates {
            self.templates = templates
        }
    }
}
