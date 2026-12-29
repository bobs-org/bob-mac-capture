import CaptureCore
import Foundation

/// Tells typos from good words: the macOS spell checker's answers, less the
/// words the vault already uses. Without the vault's list there are no typos.
@MainActor
final class CaptureSpellingStore {
    /// A new typo was found, or the vault's list changed.
    var onChange: (() -> Void)?
    /// Every word asked about so far has its answer.
    var onAnswers: (() -> Void)?
    /// Nil until Bob's first list arrives, and with a bob that has none.
    private(set) var vaultWords: Set<String>?

    var processClient: BobProcessClient? {
        didSet {
            guard processClient !== oldValue else { return }
            generation &+= 1
            isRefreshing = false
            if hasStarted { refreshVaultWords() }
        }
    }

    /// The longest the main thread checks words before keys get a turn.
    private static let slice: Duration = .milliseconds(5)
    private static let refreshInterval: TimeInterval = 24 * 60 * 60
    private static let retryInterval: TimeInterval = 5 * 60

    private let checker: any SpellingChecker
    private let now: () -> Date
    private var memory = CaptureSpellingMemory()
    private var unchecked: [String] = []
    private var checkTask: Task<Void, Never>?

    private var hasStarted = false
    private var generation: UInt64 = 0
    private var isRefreshing = false
    /// The bob that last answered or failed to, and when to ask again.
    private var askedIdentity: String?
    private var nextRefresh = Date.distantPast

    init(
        checker: any SpellingChecker, processClient: BobProcessClient? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.checker = checker
        self.processClient = processClient
        self.now = now
    }

    /// Loads the vault's words and wakes the spell service, whose first reply is
    /// slow.
    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        refreshVaultWords()
        Task { [checker] in _ = checker.knows("spelling", language: checker.language) }
    }

    func panelDidShow() {
        memory.forgetUnknownWords()
        guard hasStarted, let processClient,
            now() >= nextRefresh || processClient.identityToken != askedIdentity
        else {
            return
        }
        refreshVaultWords()
    }

    // MARK: - Words

    /// The typos among `words` that are already known. The other words are
    /// checked right after, and `onChange` reports any typo among them.
    func typos(in words: [CaptureSpellingWord]) -> [CaptureSpellingWord] {
        guard let vaultWords else {
            unchecked = []
            return []
        }
        let language = checker.language
        var next: [String] = []
        let typos = words.filter { word in
            switch memory.verdict(on: word.text, language: language, vaultWords: vaultWords) {
            case .fine: return false
            case .typo: return true
            case .ask:
                next.append(word.text)
                return false
            }
        }
        unchecked = next
        if !next.isEmpty { checkWords() }
        return typos
    }

    /// The typos among `words`, or nil while some are still being checked.
    /// `onAnswers` says when to ask again.
    func settledTypos(in words: [CaptureSpellingWord]) -> [CaptureSpellingWord]? {
        let typos = typos(in: words)
        return unchecked.isEmpty ? typos : nil
    }

    func suggestions(for word: String) -> [String] {
        checker.suggestions(for: word, language: checker.language)
    }

    /// Adds `word` to the Mac's dictionary.
    func learn(_ word: String) {
        checker.learn(word)
        settle(word, isKnown: true)
    }

    /// Takes a learned word back out.
    func unlearn(_ word: String) {
        checker.unlearn(word)
        settle(word, isKnown: false)
    }

    /// Other forms of the word, such as a capitalized one, are asked about again.
    private func settle(_ word: String, isKnown: Bool) {
        memory.forget(word)
        memory.remember(isKnown: isKnown, word: word, language: checker.language)
    }

    private func checkWords() {
        guard checkTask == nil else { return }
        checkTask = Task { [weak self] in
            var foundTypo = false
            while let self, !self.unchecked.isEmpty {
                foundTypo = self.checkSlice() || foundTypo
                // A sleep, not a yield: the run loop must get to waiting keys.
                if !self.unchecked.isEmpty { try? await Task.sleep(for: .milliseconds(1)) }
            }
            self?.checkTask = nil
            if foundTypo { self?.onChange?() }
            self?.onAnswers?()
        }
    }

    /// Whether the words of one slice hold a typo.
    private func checkSlice() -> Bool {
        let interval = CaptureSignpost.begin(CaptureSignpost.spellingCheck)
        defer { CaptureSignpost.end(interval) }
        let vaultWords = vaultWords ?? []
        let language = checker.language
        let clock = ContinuousClock()
        let deadline = clock.now + Self.slice
        var foundTypo = false
        repeat {
            guard let word = unchecked.first else { break }
            switch memory.verdict(on: word, language: language, vaultWords: vaultWords) {
            case .fine:
                unchecked.removeFirst()
            case .typo:
                foundTypo = true
                unchecked.removeFirst()
            case .ask(.isKnown):
                memory.remember(
                    isKnown: checker.knows(word, language: language), word: word,
                    language: language)
            case .ask(.firstSuggestion):
                memory.remember(
                    firstSuggestion: checker.suggestions(for: word, language: language).first,
                    word: word, language: language)
            }
        } while clock.now < deadline
        return foundTypo
    }

    // MARK: - The vault's words

    private func refreshVaultWords() {
        guard let processClient, !isRefreshing else { return }
        isRefreshing = true
        askedIdentity = processClient.identityToken
        let generation = self.generation
        Task { [weak self] in
            let token = CaptureSignpost.begin(CaptureSignpost.spellingWords)
            let result: Result<CaptureLexiconResponse, Error>
            do {
                result = .success(try await processClient.captureLexicon())
            } catch {
                result = .failure(error)
            }
            CaptureSignpost.end(token)
            self?.finish(result, generation: generation)
        }
    }

    /// A failure keeps the last good list and is tried again soon.
    private func finish(_ result: Result<CaptureLexiconResponse, Error>, generation: UInt64) {
        guard generation == self.generation else { return }
        isRefreshing = false
        var wait = Self.refreshInterval
        switch result {
        case .success(let response) where response.ok:
            use(response.words)
        case .failure(BobClientError.unsupportedCommand):
            use(nil)
        case .success, .failure:
            wait = Self.retryInterval
        }
        nextRefresh = now().addingTimeInterval(wait)
    }

    private func use(_ words: Set<String>?) {
        guard vaultWords != words else { return }
        vaultWords = words
        onChange?()
    }
}
