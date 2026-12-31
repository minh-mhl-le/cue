import Combine
import Foundation

enum SessionMode: Equatable {
    case warmup(launchMode: LaunchMode)
    case individual(RoundKind)

    var origin: SessionOrigin {
        switch self {
        case .warmup: return .warmup
        case .individual: return .individual
        }
    }

    var isWarmup: Bool {
        if case .warmup = self { return true }
        return false
    }

    var launchMode: LaunchMode {
        switch self {
        case .warmup(let mode): return mode
        case .individual: return .manual
        }
    }
}

enum SessionPhase: Equatable {
    case typing(slot: Int)
    case typingResult(slot: Int, metrics: TypingMetrics)
    case math
    case mathResult(summary: MathRoundSummary, lastProblem: ArithmeticProblem, lastInput: String)
    case triviaReady
    case trivia(index: Int)
    case triviaFeedback(item: TriviaRoundResultItem, nextIndex: Int?)
    case summary
}

final class SessionEngine: ObservableObject {
    @Published private(set) var phase: SessionPhase
    @Published private(set) var typingCharacters: [Character] = []
    @Published private(set) var typingWords: [String] = []
    @Published private(set) var remaining: Int
    @Published private(set) var running = false
    @Published private(set) var liveWPM = 0
    @Published private(set) var liveAccuracy = 100

    @Published private(set) var problem: ArithmeticProblem
    @Published private(set) var answer = ""
    @Published private(set) var mathCursor = 0
    @Published private(set) var mathScore = 0
    @Published private(set) var mathAttempts: [MathAttemptRecord] = []

    @Published private(set) var triviaPrompts: [TriviaPrompt] = []
    @Published var triviaInput = "" {
        didSet {
            guard let pending = triviaPendingCorrection else { return }
            if TriviaNormalizer.normalize(triviaInput) != TriviaNormalizer.normalize(pending.canonical) {
                triviaPendingCorrection = nil
                triviaInlineMessage = nil
            }
        }
    }
    @Published var triviaInlineMessage: String?
    @Published private(set) var triviaPendingCorrection: (raw: String, canonical: String)?
    @Published private(set) var triviaWrongAttempts: [String] = []
    @Published private(set) var triviaItems: [TriviaRoundResultItem] = []
    @Published var expandedTriviaPromptId: String?

    @Published private(set) var typingResults: [TypingMetrics] = []
    @Published private(set) var lastMathSummary: MathRoundSummary?
    @Published private(set) var lastTriviaSummary: TriviaRoundSummary?
    @Published var showingSkip = false {
        didSet {
            if showingSkip && !oldValue {
                pauseTimerForSkipDialog()
            } else if !showingSkip && oldValue {
                resumeTimerAfterSkipDialog()
            }
        }
    }

    let mode: SessionMode
    let sessionId: UUID
    let durations: RoundDurations

    private let store: HistoryStore
    private let bank: [TriviaPrompt]
    private let nowProvider: () -> Date
    private let onReturnToHub: () -> Void
    private let onCloseApp: () -> Void

    private var deadline: Date?
    private var roundStartedAt: Date?
    private var problemShownAt: Date?
    private var triviaPromptStartedAt: Date?
    private var timer: Timer?
    private var pausedRemaining: TimeInterval?
    private var pausedAt: Date?
    private var attempts = 0
    private var correctAttempts = 0
    private var ended = false
    private(set) var promptCharacters: [Character] = []

    init(
        mode: SessionMode,
        store: HistoryStore,
        durations: RoundDurations = .standard,
        bank: [TriviaPrompt] = TriviaBank.all,
        nowProvider: @escaping () -> Date = { Date() },
        useTimer: Bool = true,
        onReturnToHub: @escaping () -> Void = {},
        onCloseApp: @escaping () -> Void = {}
    ) {
        self.mode = mode
        self.sessionId = UUID()
        self.store = store
        self.durations = durations
        self.bank = bank
        self.nowProvider = nowProvider
        self.useTimer = useTimer
        self.onReturnToHub = onReturnToHub
        self.onCloseApp = onCloseApp
        let initialWords = TypingPromptGenerator.makeWords()
        self.typingWords = initialWords
        self.promptCharacters = Array(initialWords.joined(separator: " "))
        self.problem = ArithmeticProblem.make()
        self.triviaPrompts = TriviaSelector.select(
            from: bank,
            count: durations.triviaPromptCount,
            recentIds: store.data.recentTriviaPromptIds
        )

        switch mode {
        case .warmup:
            self.phase = .typing(slot: 0)
            self.remaining = durations.typing
        case .individual(.typing):
            self.phase = .typing(slot: 0)
            self.remaining = durations.typing
        case .individual(.math):
            self.phase = .math
            self.remaining = durations.math
        case .individual(.trivia):
            self.phase = .triviaReady
            self.remaining = durations.triviaPerPrompt
        }
    }

    private let useTimer: Bool

    var currentTriviaPrompt: TriviaPrompt? {
        switch phase {
        case .trivia(let index):
            return triviaPrompts.indices.contains(index) ? triviaPrompts[index] : nil
        default:
            return nil
        }
    }

    var progressIndex: Int {
        switch phase {
        case .typing(let slot), .typingResult(let slot, _):
            return slot
        case .math, .mathResult:
            return 2
        case .triviaReady, .trivia, .triviaFeedback:
            return 3
        case .summary:
            return 4
        }
    }

    var totalProgressSteps: Int {
        mode.isWarmup ? 4 : 1
    }

    func handleTypingCharacter(_ character: Character) {
        guard !showingSkip, !ended, case .typing = phase else { return }
        if checkExpired() { return }
        guard character == " " || character.isLetter,
              typingCharacters.count < promptCharacters.count else { return }
        if !running {
            startTimer(seconds: durations.typing)
        }
        let index = typingCharacters.count
        attempts += 1
        if character == promptCharacters[index] {
            correctAttempts += 1
        }
        typingCharacters.append(character)
        updateLiveTypingStats()
    }

    func handleTypingBackspace() {
        guard !showingSkip, !ended, case .typing = phase else { return }
        if checkExpired() { return }
        if !typingCharacters.isEmpty {
            typingCharacters.removeLast()
        }
    }

    func continueAfterTypingResult() {
        guard !showingSkip, !ended, case .typingResult(let slot, _) = phase else { return }
        if !mode.isWarmup {
            phase = .summary
            return
        }
        if slot == 0 {
            typingCharacters = []
            let nextWords = TypingPromptGenerator.makeWords()
            typingWords = nextWords
            promptCharacters = Array(nextWords.joined(separator: " "))
            attempts = 0
            correctAttempts = 0
            liveWPM = 0
            liveAccuracy = 100
            remaining = durations.typing
            running = false
            phase = .typing(slot: 1)
        } else {
            answer = ""
            mathCursor = 0
            mathScore = 0
            mathAttempts = []
            problem = ArithmeticProblem.make()
            remaining = durations.math
            running = false
            phase = .math
        }
    }

    func startMathIfReady() {
        guard !showingSkip, !ended, case .math = phase, !running else { return }
        problemShownAt = nowProvider()
        startTimer(seconds: durations.math)
    }

    func handleMathDigit(_ character: Character) {
        guard !showingSkip, !ended, case .math = phase else { return }
        if !running { return }
        if checkExpired() { return }
        guard character.isASCII, character.isNumber, answer.count < 6 else { return }
        let clamped = min(max(0, mathCursor), answer.count)
        let idx = answer.index(answer.startIndex, offsetBy: clamped)
        answer.insert(character, at: idx)
        mathCursor = clamped + 1
        checkMathAnswer()
    }

    func handleMathBackspace() {
        guard !showingSkip, !ended, case .math = phase, running else { return }
        if checkExpired() { return }
        let clamped = min(max(0, mathCursor), answer.count)
        guard clamped > 0 else { return }
        let idx = answer.index(answer.startIndex, offsetBy: clamped - 1)
        answer.remove(at: idx)
        mathCursor = clamped - 1
        checkMathAnswer()
    }

    func handleMathDelete() {
        guard !showingSkip, !ended, case .math = phase, running else { return }
        if checkExpired() { return }
        let clamped = min(max(0, mathCursor), answer.count)
        guard clamped < answer.count else { return }
        let idx = answer.index(answer.startIndex, offsetBy: clamped)
        answer.remove(at: idx)
        mathCursor = clamped
        checkMathAnswer()
    }

    func moveMathCursorLeft() {
        guard !showingSkip, !ended, case .math = phase, running else { return }
        if checkExpired() { return }
        mathCursor = max(0, mathCursor - 1)
    }

    func moveMathCursorRight() {
        guard !showingSkip, !ended, case .math = phase, running else { return }
        if checkExpired() { return }
        mathCursor = min(answer.count, mathCursor + 1)
    }

    func moveMathCursorToStart() {
        guard !showingSkip, !ended, case .math = phase, running else { return }
        if checkExpired() { return }
        mathCursor = 0
    }

    func moveMathCursorToEnd() {
        guard !showingSkip, !ended, case .math = phase, running else { return }
        if checkExpired() { return }
        mathCursor = answer.count
    }

    private func checkMathAnswer() {
        guard !answer.isEmpty, Int(answer) == problem.answer else { return }
        let now = nowProvider()
        let elapsedMs = max(0, Int(((problemShownAt.map { now.timeIntervalSince($0) } ?? 0) * 1000).rounded()))
        mathAttempts.append(
            MathAttemptRecord(
                operation: problem.operation,
                responseTimeMs: elapsedMs,
                expression: problem.expression,
                answer: problem.answer
            )
        )
        mathScore += 1
        answer = ""
        mathCursor = 0
        problem = ArithmeticProblem.make()
        problemShownAt = now
    }

    func startTrivia() {
        guard !showingSkip, !ended, case .triviaReady = phase else { return }
        guard !triviaPrompts.isEmpty else {
            finishTriviaRound()
            return
        }
        beginTriviaPrompt(index: 0)
    }

    private func beginTriviaPrompt(index: Int) {
        triviaPendingCorrection = nil
        triviaInput = ""
        triviaInlineMessage = nil
        triviaWrongAttempts = []
        triviaPromptStartedAt = nowProvider()
        phase = .trivia(index: index)
        startTimer(seconds: durations.triviaPerPrompt)
    }

    func submitTriviaAnswer() {
        guard !showingSkip, !ended, case .trivia(let index) = phase else { return }
        if checkExpired() { return }
        let prompt = triviaPrompts[index]
        let submitted = triviaInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let norm = TriviaNormalizer.normalize(submitted)
        guard !norm.isEmpty else {
            return
        }
        if let pending = triviaPendingCorrection,
           norm == TriviaNormalizer.normalize(pending.canonical) {
            let exact = prompt.evaluate(input: pending.canonical)
            if exact.accepted, let canonical = exact.canonical {
                let confirmed = TriviaMatchResult(
                    accepted: true,
                    canonical: canonical,
                    rarity: exact.rarity,
                    tier: exact.tier,
                    matchedViaTypo: true
                )
                triviaPendingCorrection = nil
                triviaInlineMessage = nil
                recordTriviaItem(
                    prompt: prompt,
                    index: index,
                    submitted: pending.raw,
                    match: confirmed,
                    timedOut: false
                )
                return
            }
        }
        let match = prompt.evaluate(input: submitted)
        if match.accepted, let canonical = match.canonical {
            if match.matchedViaTypo {
                triviaPendingCorrection = nil
                triviaInput = canonical
                triviaPendingCorrection = (raw: submitted, canonical: canonical)
                triviaInlineMessage = "“\(submitted)” → “\(canonical)” — submit again to confirm · or edit"
            } else {
                triviaPendingCorrection = nil
                triviaInlineMessage = nil
                recordTriviaItem(
                    prompt: prompt,
                    index: index,
                    submitted: submitted,
                    match: match,
                    timedOut: false
                )
            }
        } else {
            triviaPendingCorrection = nil
            let alreadyTried = triviaWrongAttempts.contains { TriviaNormalizer.normalize($0) == norm }
            if alreadyTried {
                triviaInlineMessage = "Already tried “\(submitted)” — try another."
            } else {
                triviaWrongAttempts.append(submitted)
                triviaInlineMessage = "“\(submitted)” isn’t on the list — try again."
            }
        }
    }

    private func recordTriviaItem(
        prompt: TriviaPrompt,
        index: Int,
        submitted: String,
        match: TriviaMatchResult,
        timedOut: Bool
    ) {
        stopTimer()
        let now = nowProvider()
        let elapsedSeconds = triviaPromptStartedAt.map { now.timeIntervalSince($0) } ?? TimeInterval(durations.triviaPerPrompt)
        let clampedMs = max(0, min(durations.triviaPerPrompt * 1000, Int((elapsedSeconds * 1000).rounded())))
        let item = TriviaRoundResultItem(
            promptId: prompt.id,
            category: prompt.category,
            prompt: prompt.prompt,
            submitted: submitted,
            matchedCanonical: match.accepted ? match.canonical : nil,
            rarity: match.accepted ? match.rarity : 0,
            responseTimeMs: clampedMs,
            timedOut: timedOut,
            examples: prompt.rarestExamples.map { $0.canonical },
            tier: match.accepted ? match.tier : nil,
            wrongAttempts: triviaWrongAttempts.isEmpty ? nil : triviaWrongAttempts,
            matchedViaTypo: match.accepted ? match.matchedViaTypo : nil,
            allAnswers: nil
        )
        triviaItems.append(item)
        triviaPendingCorrection = nil
        triviaInlineMessage = nil
        let next = index + 1 < triviaPrompts.count ? index + 1 : nil
        phase = .triviaFeedback(item: item, nextIndex: next)
    }

    func continueAfterMathResult() {
        guard !showingSkip, !ended, case .mathResult = phase else { return }
        if mode.isWarmup {
            triviaPrompts = TriviaSelector.select(
                from: bank,
                count: durations.triviaPromptCount,
                recentIds: store.data.recentTriviaPromptIds
            )
            triviaItems = []
            triviaPendingCorrection = nil
            triviaInput = ""
            triviaInlineMessage = nil
            triviaWrongAttempts = []
            remaining = durations.triviaPerPrompt
            phase = .triviaReady
        } else {
            phase = .summary
        }
    }

    func continueAfterTriviaFeedback() {
        guard !showingSkip, !ended, case .triviaFeedback(_, let nextIndex) = phase else { return }
        if let nextIndex {
            beginTriviaPrompt(index: nextIndex)
        } else {
            finishTriviaRound()
        }
    }

    private func finishTriviaRound() {
        stopTimer()
        let total = triviaItems.reduce(0) { $0 + $1.rarity }
        let summary = TriviaRoundSummary(
            items: triviaItems,
            totalScore: total,
            durationPerPrompt: durations.triviaPerPrompt
        )
        lastTriviaSummary = summary
        store.recordRound(
            RoundRecord.triviaRecord(
                timestamp: nowProvider(),
                origin: mode.origin,
                warmupSessionId: mode.isWarmup ? sessionId : nil,
                summary: summary
            )
        )
        if mode.isWarmup {
            store.recordWarmupCompletion(sessionId: sessionId, completedAt: nowProvider())
        }
        phase = .summary
    }

    func handleReturn() {
        guard !showingSkip, !ended else { return }
        switch phase {
        case .typingResult:
            continueAfterTypingResult()
        case .math:
            if !running {
                startMathIfReady()
            }
        case .mathResult:
            continueAfterMathResult()
        case .triviaReady:
            startTrivia()
        case .triviaFeedback:
            continueAfterTriviaFeedback()
        default:
            break
        }
    }

    func tick(at now: Date? = nil) {
        guard !showingSkip, !ended else { return }
        let current = now ?? nowProvider()
        guard let deadline else { return }
        let secondsLeft = deadline.timeIntervalSince(current)
        if secondsLeft <= 0 {
            finishCurrentTimedPhase()
        } else {
            remaining = Int(ceil(secondsLeft))
            if case .typing = phase {
                updateLiveTypingStats(at: current)
            }
        }
    }

    func forceFinishRoundForTesting() {
        finishCurrentTimedPhase()
    }

    func setMathProblemForTesting(_ problem: ArithmeticProblem) {
        self.problem = problem
        self.answer = ""
        self.mathCursor = 0
    }

    private func checkExpired() -> Bool {
        if let deadline, nowProvider() >= deadline {
            finishCurrentTimedPhase()
            return true
        }
        return false
    }

    private func finishCurrentTimedPhase() {
        stopTimer()
        switch phase {
        case .typing(let slot):
            let correctlyTyped = zip(typingCharacters, promptCharacters).filter { $0 == $1 }.count
            let metrics = TypingMetrics(
                wordsPerMinute: TypingMetrics.computeFinalWPM(correctChars: correctlyTyped, durationSeconds: durations.typing),
                accuracy: TypingMetrics.computeAccuracy(correctAttempts: correctAttempts, attempts: attempts),
                correctChars: correctlyTyped,
                attempts: attempts,
                durationSeconds: durations.typing
            )
            typingResults.append(metrics)
            liveWPM = metrics.wordsPerMinute
            liveAccuracy = metrics.accuracy
            store.recordRound(
                RoundRecord.typingRecord(
                    timestamp: nowProvider(),
                    origin: mode.origin,
                    warmupSessionId: mode.isWarmup ? sessionId : nil,
                    slot: slot,
                    metrics: metrics
                )
            )
            phase = .typingResult(slot: slot, metrics: metrics)

        case .math:
            remaining = 0
            let lastProblem = problem
            let lastInput = answer
            let summary = MathRoundSummary(
                score: mathScore,
                durationSeconds: durations.math,
                attempts: mathAttempts
            )
            lastMathSummary = summary
            store.recordRound(
                RoundRecord.mathRecord(
                    timestamp: nowProvider(),
                    origin: mode.origin,
                    warmupSessionId: mode.isWarmup ? sessionId : nil,
                    summary: summary
                )
            )
            answer = ""
            mathCursor = 0
            phase = .mathResult(summary: summary, lastProblem: lastProblem, lastInput: lastInput)

        case .trivia(let index):
            let prompt = triviaPrompts[index]
            if let pending = triviaPendingCorrection {
                triviaPendingCorrection = nil
                recordTriviaItem(
                    prompt: prompt,
                    index: index,
                    submitted: pending.raw,
                    match: TriviaMatchResult(accepted: false, canonical: nil, rarity: 0),
                    timedOut: true
                )
            } else {
                let submitted = triviaInput.trimmingCharacters(in: .whitespacesAndNewlines)
                let match = prompt.evaluate(input: submitted)
                recordTriviaItem(
                    prompt: prompt,
                    index: index,
                    submitted: submitted,
                    match: match,
                    timedOut: !match.accepted
                )
            }

        default:
            break
        }
    }

    func confirmSkip() {
        guard !ended else { return }
        ended = true
        stopTimer()
        switch SessionRules.skipOutcome(for: mode.launchMode) {
        case .returnToHub:
            onReturnToHub()
        case .closeApp:
            onCloseApp()
        }
    }

    func backToHub() {
        guard !ended else { return }
        ended = true
        stopTimer()
        onReturnToHub()
    }

    func closeApp() {
        guard !ended else { return }
        ended = true
        stopTimer()
        onCloseApp()
    }

    func stopForReplacement() {
        ended = true
        stopTimer()
    }

    private func pauseTimerForSkipDialog() {
        guard !ended, running, let deadline else { return }
        let now = nowProvider()
        pausedRemaining = max(0, deadline.timeIntervalSince(now))
        pausedAt = now
        timer?.invalidate()
        timer = nil
        self.deadline = nil
    }

    private func resumeTimerAfterSkipDialog() {
        guard !ended, running, let pausedRemaining else { return }
        let now = nowProvider()
        if let pausedAt {
            let delta = max(0, now.timeIntervalSince(pausedAt))
            roundStartedAt = roundStartedAt?.addingTimeInterval(delta)
            problemShownAt = problemShownAt?.addingTimeInterval(delta)
            triviaPromptStartedAt = triviaPromptStartedAt?.addingTimeInterval(delta)
        }
        self.pausedRemaining = nil
        self.pausedAt = nil
        deadline = now.addingTimeInterval(pausedRemaining)
        remaining = max(0, Int(ceil(pausedRemaining)))
        guard useTimer else { return }
        let newTimer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.tick()
        }
        timer = newTimer
        RunLoop.main.add(newTimer, forMode: .common)
    }

    private func updateLiveTypingStats(at now: Date? = nil) {
        let current = now ?? nowProvider()
        guard let started = roundStartedAt else {
            liveWPM = 0
            liveAccuracy = 100
            return
        }
        let elapsed = current.timeIntervalSince(started)
        let correctlyTyped = zip(typingCharacters, promptCharacters).filter { $0 == $1 }.count
        liveWPM = TypingMetrics.computeWPM(correctChars: correctlyTyped, elapsedSeconds: elapsed)
        liveAccuracy = attempts == 0 ? 100 : TypingMetrics.computeAccuracy(correctAttempts: correctAttempts, attempts: attempts)
    }

    private func startTimer(seconds: Int) {
        stopTimer()
        let start = nowProvider()
        roundStartedAt = start
        deadline = start.addingTimeInterval(TimeInterval(seconds))
        remaining = seconds
        running = true
        guard useTimer else { return }
        let newTimer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.tick()
        }
        timer = newTimer
        RunLoop.main.add(newTimer, forMode: .common)
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
        deadline = nil
        pausedRemaining = nil
        pausedAt = nil
        running = false
    }

    deinit {
        timer?.invalidate()
    }
}
