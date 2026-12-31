import Foundation

enum LaunchMode: String, Codable, Equatable {
    case manual
    case idleTrigger
}

enum SessionOrigin: String, Codable, CaseIterable, Equatable {
    case warmup
    case individual

    var label: String {
        switch self {
        case .warmup: return "Warm-up"
        case .individual: return "Individual"
        }
    }
}

enum HistoryOriginFilter: String, CaseIterable, Equatable {
    case all
    case warmup
    case individual

    var label: String {
        switch self {
        case .all: return "All"
        case .warmup: return "Warm-ups"
        case .individual: return "Individual"
        }
    }

    func matches(_ origin: SessionOrigin) -> Bool {
        switch self {
        case .all: return true
        case .warmup: return origin == .warmup
        case .individual: return origin == .individual
        }
    }
}

enum HistoryRange: String, CaseIterable, Equatable {
    case week
    case month
    case quarter
    case all

    var label: String {
        switch self {
        case .week: return "7 days"
        case .month: return "30 days"
        case .quarter: return "90 days"
        case .all: return "All time"
        }
    }

    var days: Int? {
        switch self {
        case .week: return 7
        case .month: return 30
        case .quarter: return 90
        case .all: return nil
        }
    }
}

enum RoundKind: String, Codable, CaseIterable, Equatable {
    case typing
    case math
    case trivia

    var label: String {
        switch self {
        case .typing: return "Typing"
        case .math: return "Mental math"
        case .trivia: return "Trivia"
        }
    }
}

enum SkipOutcome: Equatable {
    case returnToHub
    case closeApp
}

enum SessionRules {
    static let typingSeconds = 15
    static let mathSeconds = 120
    static let triviaSecondsPerPrompt = 25
    static let triviaPromptsPerRound = 7

    static func skipOutcome(for mode: LaunchMode) -> SkipOutcome {
        switch mode {
        case .manual: return .returnToHub
        case .idleTrigger: return .closeApp
        }
    }

    static let autoWarmupArgument = "--auto-warmup"
    static let autoWarmupNotification = "com.minhle.cue.autoWarmup"

    static func launchMode(from arguments: [String]) -> LaunchMode {
        arguments.contains(autoWarmupArgument) ? .idleTrigger : .manual
    }
}

struct RoundDurations: Equatable {
    let typing: Int
    let math: Int
    let triviaPerPrompt: Int
    let triviaPromptCount: Int

    static let standard = RoundDurations(
        typing: SessionRules.typingSeconds,
        math: SessionRules.mathSeconds,
        triviaPerPrompt: SessionRules.triviaSecondsPerPrompt,
        triviaPromptCount: SessionRules.triviaPromptsPerRound
    )
}

struct TypingMetrics: Codable, Equatable {
    let wordsPerMinute: Int
    let accuracy: Int
    let correctChars: Int
    let attempts: Int
    let durationSeconds: Int

    static func computeWPM(correctChars: Int, elapsedSeconds: TimeInterval) -> Int {
        guard correctChars > 0, elapsedSeconds > 0 else { return 0 }
        let minutes = max(elapsedSeconds, 0.5) / 60.0
        return Int((Double(correctChars) / 5.0 / minutes).rounded())
    }

    static func computeFinalWPM(correctChars: Int, durationSeconds: Int) -> Int {
        guard correctChars > 0, durationSeconds > 0 else { return 0 }
        let minutes = Double(durationSeconds) / 60.0
        return Int((Double(correctChars) / 5.0 / minutes).rounded())
    }

    static func computeAccuracy(correctAttempts: Int, attempts: Int) -> Int {
        guard attempts > 0 else { return 0 }
        return Int((100.0 * Double(correctAttempts) / Double(attempts)).rounded())
    }
}

enum TypingPromptGenerator {
    static let vocabulary: [String] = """
    river light near window field paper quiet morning land soft after mountain wide switch
    open bridge glass coast another still across map north wind space bright early trail
    reach garden point ocean often every line clear sun green build place water time
    turn found mile story learn day spring walk cloud stone simple road small sound
    move rest deep world bring view change shape tree listen think once again west
    under leaf far close blue keep path sky snow shore find watch grain harbor desk
    frame silver timber warm plain fold draft spark bench signal clock mirror route
    """.split(whereSeparator: { $0.isWhitespace }).map(String.init)

    static func makeWords(count: Int = 180) -> [String] {
        var rng = SystemRandomNumberGenerator()
        return makeWords(count: count, using: &rng)
    }

    static func makeWords<R: RandomNumberGenerator>(count: Int = 180, using rng: inout R) -> [String] {
        var words: [String] = []
        words.reserveCapacity(count)
        for _ in 0..<count {
            var candidate = vocabulary.randomElement(using: &rng) ?? "light"
            if let last = words.last, vocabulary.count > 1 {
                var tries = 0
                while candidate == last && tries < 6 {
                    candidate = vocabulary.randomElement(using: &rng) ?? "light"
                    tries += 1
                }
            }
            words.append(candidate)
        }
        return words
    }
}

struct TypingLine: Equatable {
    let startIndex: Int
    /// Exclusive index including the trailing wrap space (if not the final line).
    let endIndex: Int
    /// Exclusive index excluding the trailing wrap space for clean visual rendering.
    let displayEndIndex: Int
}

struct TypingWindow: Equatable {
    let lines: [TypingLine]
    let firstVisibleLine: Int
    let currentLineIndex: Int
}

enum TypingLineLayout {
    static func wrap(words: [String], maxCharsPerLine: Int) -> [TypingLine] {
        guard !words.isEmpty else { return [] }
        let limit = max(12, maxCharsPerLine)
        var lines: [TypingLine] = []
        var cursor = 0
        var lineStart = 0
        var lineLength = 0

        for (i, word) in words.enumerated() {
            let isLast = i == words.count - 1
            let wordLen = word.count
            if lineLength == 0 {
                lineStart = cursor
                lineLength = wordLen
            } else if lineLength + 1 + wordLen <= limit {
                lineLength += 1 + wordLen
            } else {
                // Close previous line. Its trailing space sits right at `lineStart + lineLength`.
                let displayEnd = lineStart + lineLength
                lines.append(TypingLine(startIndex: lineStart, endIndex: displayEnd + 1, displayEndIndex: displayEnd))
                lineStart = cursor
                lineLength = wordLen
            }
            cursor += wordLen + (isLast ? 0 : 1)
        }
        let finalDisplayEnd = lineStart + lineLength
        lines.append(TypingLine(startIndex: lineStart, endIndex: finalDisplayEnd, displayEndIndex: finalDisplayEnd))
        return lines
    }

    static func visibleWindow(lines: [TypingLine], position: Int, visibleCount: Int = 3) -> TypingWindow {
        guard !lines.isEmpty else {
            return TypingWindow(lines: [], firstVisibleLine: 0, currentLineIndex: 0)
        }
        let currentIndex = lines.firstIndex { position >= $0.startIndex && position < $0.endIndex }
            ?? (lines.count - 1)
        let firstVisible: Int
        if lines.count <= visibleCount || currentIndex < visibleCount - 1 {
            firstVisible = 0
        } else {
            firstVisible = min(currentIndex - 1, lines.count - visibleCount)
        }
        let lastExclusive = min(lines.count, firstVisible + visibleCount)
        return TypingWindow(
            lines: Array(lines[firstVisible..<lastExclusive]),
            firstVisibleLine: firstVisible,
            currentLineIndex: currentIndex
        )
    }
}

enum MathOperation: String, Codable, CaseIterable, Equatable {
    case add
    case subtract
    case multiply
    case divide

    var symbol: String {
        switch self {
        case .add: return "+"
        case .subtract: return "−"
        case .multiply: return "×"
        case .divide: return "÷"
        }
    }

    var label: String {
        switch self {
        case .add: return "Addition"
        case .subtract: return "Subtraction"
        case .multiply: return "Multiplication"
        case .divide: return "Division"
        }
    }
}

struct ArithmeticProblem: Equatable {
    let expression: String
    let answer: Int
    let operation: MathOperation

    static func make(operation: MathOperation? = nil) -> ArithmeticProblem {
        var rng = SystemRandomNumberGenerator()
        return make(operation: operation, using: &rng)
    }

    static func make<R: RandomNumberGenerator>(operation: MathOperation? = nil, using rng: inout R) -> ArithmeticProblem {
        let op = operation ?? MathOperation.allCases.randomElement(using: &rng) ?? .add
        switch op {
        case .add:
            let first = Int.random(in: 2...100, using: &rng)
            let second = Int.random(in: 2...100, using: &rng)
            return ArithmeticProblem(expression: "\(first) + \(second)", answer: first + second, operation: .add)
        case .subtract:
            let first = Int.random(in: 2...100, using: &rng)
            let second = Int.random(in: 2...100, using: &rng)
            return ArithmeticProblem(expression: "\(first + second) − \(first)", answer: second, operation: .subtract)
        case .multiply:
            let first = Int.random(in: 2...12, using: &rng)
            let second = Int.random(in: 2...100, using: &rng)
            return ArithmeticProblem(expression: "\(first) × \(second)", answer: first * second, operation: .multiply)
        case .divide:
            let first = Int.random(in: 2...12, using: &rng)
            let second = Int.random(in: 2...100, using: &rng)
            return ArithmeticProblem(expression: "\(first * second) ÷ \(first)", answer: second, operation: .divide)
        }
    }
}

struct MathAttemptRecord: Codable, Equatable {
    let operation: MathOperation
    let responseTimeMs: Int
    let expression: String
    let answer: Int
}

struct MathRoundSummary: Codable, Equatable {
    let score: Int
    let durationSeconds: Int
    let attempts: [MathAttemptRecord]

    var averageResponseTimeMs: Int? {
        guard !attempts.isEmpty else { return nil }
        let total = attempts.reduce(0) { $0 + $1.responseTimeMs }
        return Int((Double(total) / Double(attempts.count)).rounded())
    }

    func averageResponseTimeMs(for operation: MathOperation) -> Int? {
        let matching = attempts.filter { $0.operation == operation }
        guard !matching.isEmpty else { return nil }
        let total = matching.reduce(0) { $0 + $1.responseTimeMs }
        return Int((Double(total) / Double(matching.count)).rounded())
    }
}

enum TriviaTier: Int, Codable, CaseIterable, Comparable {
    case common = 10
    case tooClever = 15
    case solid = 30
    case rare = 60
    case deepCut = 85
    case standout = 100

    static func < (lhs: TriviaTier, rhs: TriviaTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var points: Int { rawValue }

    var label: String {
        switch self {
        case .common: return "Common"
        case .tooClever: return "Too Clever"
        case .solid: return "Solid"
        case .rare: return "Rare"
        case .deepCut: return "Deep Cut"
        case .standout: return "Standout"
        }
    }

    var flavor: String {
        switch self {
        case .common: return "The answer everyone blurts out."
        case .tooClever: return "The go-to “obscure” pick that isn’t actually that obscure."
        case .solid: return "Clean pull — right past the obvious picks."
        case .rare: return "Genuinely uncommon. Nice pull."
        case .deepCut: return "True obscurity. Few reach this far."
        case .standout: return "The standout gem of this prompt."
        }
    }

    static func from(rarity: Int) -> TriviaTier {
        if let exact = TriviaTier(rawValue: rarity) { return exact }
        switch rarity {
        case ...12: return .common
        case ...20: return .tooClever
        case ...45: return .solid
        case ...72: return .rare
        case ...92: return .deepCut
        default: return .standout
        }
    }

    static var maxScorePerRound: Int {
        SessionRules.triviaPromptsPerRound * TriviaTier.standout.rawValue
    }
}

struct TriviaAnswer: Codable, Equatable {
    let canonical: String
    let aliases: [String]
    let rarity: Int

    var tier: TriviaTier {
        TriviaTier.from(rarity: rarity)
    }
}

struct TriviaRankedChoice: Codable, Identifiable, Equatable {
    var id: String { "\(points)-\(canonical)" }
    let canonical: String
    let tier: TriviaTier
    let points: Int
}

enum TriviaNormalizer {
    static func normalize(_ raw: String) -> String {
        let folded = raw
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
        let cleaned = folded.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "+" || scalar == "#" {
                return Character(scalar)
            }
            if scalar == "&" {
                return " "
            }
            return " "
        }
        var tokens = String(cleaned).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if let first = tokens.first, first == "the" || first == "a" || first == "an", tokens.count > 1 {
            tokens.removeFirst()
        }
        return tokens.joined(separator: " ")
    }

    static func maxAllowedEditDistance(for normalizedTarget: String) -> Int {
        let length = normalizedTarget.count
        if length <= 4 { return 0 }
        if length <= 8 { return 1 }
        return 2
    }

    /// Optimal string alignment (restricted Damerau-Levenshtein) distance.
    static func editDistance(_ a: String, _ b: String) -> Int {
        let lhs = Array(a)
        let rhs = Array(b)
        if lhs.isEmpty { return rhs.count }
        if rhs.isEmpty { return lhs.count }
        var dp = Array(repeating: Array(repeating: 0, count: rhs.count + 1), count: lhs.count + 1)
        for i in 0...lhs.count { dp[i][0] = i }
        for j in 0...rhs.count { dp[0][j] = j }
        for i in 1...lhs.count {
            for j in 1...rhs.count {
                let cost = lhs[i - 1] == rhs[j - 1] ? 0 : 1
                var best = min(
                    dp[i - 1][j] + 1,
                    dp[i][j - 1] + 1,
                    dp[i - 1][j - 1] + cost
                )
                if i > 1 && j > 1 && lhs[i - 1] == rhs[j - 2] && lhs[i - 2] == rhs[j - 1] {
                    best = min(best, dp[i - 2][j - 2] + 1)
                }
                dp[i][j] = best
            }
        }
        return dp[lhs.count][rhs.count]
    }
}

struct TriviaMatchResult: Equatable {
    let accepted: Bool
    let canonical: String?
    let rarity: Int
    let tier: TriviaTier?
    let matchedViaTypo: Bool

    init(accepted: Bool, canonical: String?, rarity: Int, tier: TriviaTier? = nil, matchedViaTypo: Bool = false) {
        self.accepted = accepted
        self.canonical = canonical
        self.rarity = rarity
        self.tier = tier ?? (accepted ? TriviaTier.from(rarity: rarity) : nil)
        self.matchedViaTypo = matchedViaTypo
    }
}

struct TriviaPrompt: Codable, Identifiable, Equatable {
    let id: String
    let category: String
    let prompt: String
    let answers: [TriviaAnswer]

    func evaluate(input: String) -> TriviaMatchResult {
        let normalized = TriviaNormalizer.normalize(input)
        guard !normalized.isEmpty else {
            return TriviaMatchResult(accepted: false, canonical: nil, rarity: 0)
        }
        // Pass 1: exact normalized match on canonical or alias.
        for answer in answers {
            if TriviaNormalizer.normalize(answer.canonical) == normalized {
                let tier = answer.tier
                return TriviaMatchResult(accepted: true, canonical: answer.canonical, rarity: tier.points, tier: tier, matchedViaTypo: false)
            }
            for alias in answer.aliases where TriviaNormalizer.normalize(alias) == normalized {
                let tier = answer.tier
                return TriviaMatchResult(accepted: true, canonical: answer.canonical, rarity: tier.points, tier: tier, matchedViaTypo: false)
            }
        }
        // Pass 2: safe bounded typo match on longer targets (never collapses short symbols like C/C#/C++ or Go/Io).
        var bestMatch: (answer: TriviaAnswer, distance: Int)?
        for answer in answers {
            let candidates = [answer.canonical] + answer.aliases
            for candidate in candidates {
                let target = TriviaNormalizer.normalize(candidate)
                let shortest = min(target.count, normalized.count)
                guard shortest >= 5 else { continue }
                let limit = TriviaNormalizer.maxAllowedEditDistance(for: target)
                guard limit > 0, abs(target.count - normalized.count) <= limit else { continue }
                let dist = TriviaNormalizer.editDistance(normalized, target)
                guard dist <= limit else { continue }
                if let current = bestMatch {
                    if dist < current.distance || (dist == current.distance && answer.rarity > current.answer.rarity) {
                        bestMatch = (answer, dist)
                    }
                } else {
                    bestMatch = (answer, dist)
                }
            }
        }
        if let best = bestMatch {
            let tier = best.answer.tier
            return TriviaMatchResult(accepted: true, canonical: best.answer.canonical, rarity: tier.points, tier: tier, matchedViaTypo: true)
        }
        return TriviaMatchResult(accepted: false, canonical: nil, rarity: 0)
    }

    var rankedAnswers: [TriviaAnswer] {
        answers.sorted { lhs, rhs in
            if lhs.tier.points != rhs.tier.points {
                return lhs.tier.points > rhs.tier.points
            }
            return lhs.canonical.localizedCaseInsensitiveCompare(rhs.canonical) == .orderedAscending
        }
    }

    var rankedChoices: [TriviaRankedChoice] {
        rankedAnswers.map { TriviaRankedChoice(canonical: $0.canonical, tier: $0.tier, points: $0.tier.points) }
    }

    var rarestExamples: [TriviaAnswer] {
        Array(rankedAnswers.prefix(3))
    }
}

struct TriviaRoundResultItem: Codable, Identifiable, Equatable {
    var id: String { promptId }
    let promptId: String
    let category: String
    let prompt: String
    let submitted: String
    let matchedCanonical: String?
    let rarity: Int
    let responseTimeMs: Int
    let timedOut: Bool
    let examples: [String]
    let tier: TriviaTier?
    let wrongAttempts: [String]?
    let matchedViaTypo: Bool?
    let allAnswers: [TriviaRankedChoice]?

    init(
        promptId: String,
        category: String,
        prompt: String,
        submitted: String,
        matchedCanonical: String?,
        rarity: Int,
        responseTimeMs: Int,
        timedOut: Bool,
        examples: [String],
        tier: TriviaTier? = nil,
        wrongAttempts: [String]? = nil,
        matchedViaTypo: Bool? = nil,
        allAnswers: [TriviaRankedChoice]? = nil
    ) {
        self.promptId = promptId
        self.category = category
        self.prompt = prompt
        self.submitted = submitted
        self.matchedCanonical = matchedCanonical
        self.rarity = rarity
        self.responseTimeMs = responseTimeMs
        self.timedOut = timedOut
        self.examples = examples
        self.tier = tier
        self.wrongAttempts = wrongAttempts
        self.matchedViaTypo = matchedViaTypo
        self.allAnswers = allAnswers
    }

    var resolvedTier: TriviaTier? {
        if let tier { return tier }
        guard matchedCanonical != nil else { return nil }
        return TriviaTier.from(rarity: rarity)
    }
}

struct TriviaRoundSummary: Codable, Equatable {
    let items: [TriviaRoundResultItem]
    let totalScore: Int
    let durationPerPrompt: Int

    var acceptedCount: Int {
        items.filter { $0.matchedCanonical != nil }.count
    }

    var maxPossibleScore: Int {
        items.count * TriviaTier.standout.points
    }

    var averageResponseTimeMs: Int? {
        guard !items.isEmpty else { return nil }
        let total = items.reduce(0) { $0 + $1.responseTimeMs }
        return Int((Double(total) / Double(items.count)).rounded())
    }
}

enum TriviaSelector {
    static func select(
        from bank: [TriviaPrompt],
        count: Int = SessionRules.triviaPromptsPerRound,
        recentIds: [String] = []
    ) -> [TriviaPrompt] {
        var rng = SystemRandomNumberGenerator()
        return select(from: bank, count: count, recentIds: recentIds, using: &rng)
    }

    static func select<R: RandomNumberGenerator>(
        from bank: [TriviaPrompt],
        count: Int = SessionRules.triviaPromptsPerRound,
        recentIds: [String] = [],
        using rng: inout R
    ) -> [TriviaPrompt] {
        guard !bank.isEmpty, count > 0 else { return [] }
        let target = min(count, bank.count)
        let recentSet = Set(recentIds)
        var fresh = bank.filter { !recentSet.contains($0.id) }
        var stale = bank.filter { recentSet.contains($0.id) }
        fresh.shuffle(using: &rng)
        stale.shuffle(using: &rng)

        var chosen: [TriviaPrompt] = []
        chosen.reserveCapacity(target)
        for item in fresh {
            if chosen.count == target { break }
            chosen.append(item)
        }
        if chosen.count < target {
            for item in stale {
                if chosen.count == target { break }
                if !chosen.contains(where: { $0.id == item.id }) {
                    chosen.append(item)
                }
            }
        }
        return chosen
    }

    static func updatedRecentIds(existing: [String], added: [String], limit: Int = 28) -> [String] {
        var seen = Set<String>()
        var combined: [String] = []
        for id in added + existing where !seen.contains(id) {
            seen.insert(id)
            combined.append(id)
        }
        if combined.count > limit {
            return Array(combined.prefix(limit))
        }
        return combined
    }
}
