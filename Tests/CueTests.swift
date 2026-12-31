import Foundation

private struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

private final class TestClock {
    var now: Date
    init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        self.now = start
    }
    func advance(_ seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}

private func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: StaticString = #file, line: UInt = #line) {
    if !condition() {
        fputs("FAIL [\(file):\(line)]: \(message)\n", stderr)
        exit(1)
    }
}

@main
enum CueTests {
    static func main() {
        testIdleEvaluation()
        testTypingMetricsAndPrompts()
        testTypingLineLayoutSlidingWindow()
        testMathProblems()
        testMathMovableCaret()
        testTriviaBankAndAliases()
        testTriviaFuzzyMatchingAndRanking()
        testTriviaSelectorAvoidsRecentRepeats()
        testLaunchAndSkipRules()
        testSkipAlertPausesTimer()
        testTypingAndMathBackspaceAndLiveTick()
        testFullWarmupTransitionsAndHistory()
        testSkipSavesCompletedRoundsWithoutFullWarmup()
        testIndividualPlayAndHistoryFilters()
        testTriviaRetryUntilAcceptedAndTimeout()
        testTriviaTypoTwoStepConfirm()
        testTriviaTimeoutAndCompletionDedup()
        testLegacyTriviaHistoryDecode()
        testHistoryCorruptRecovery()
        testLegacyHistoryMigration()
        print("All Cue tests passed.")
    }

    static func makeTempHistoryURL() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cue-tests-\(UUID().uuidString)", isDirectory: true)
        return dir.appendingPathComponent("history.json")
    }

    static func cleanupTempHistory(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    static func testIdleEvaluation() {
        let eightHours: TimeInterval = 28_800
        expect(IdleEvaluation.reachedThreshold(previousIdle: 0, currentIdle: 28_800, elapsed: 1, threshold: eightHours), "starts after long idle")
        expect(IdleEvaluation.reachedThreshold(previousIdle: 28_799.5, currentIdle: 0.4, elapsed: 1, threshold: eightHours), "input right after threshold")
        expect(!IdleEvaluation.reachedThreshold(previousIdle: 28_799.5, currentIdle: 0.8, elapsed: 1, threshold: eightHours), "input before threshold")
        expect(!IdleEvaluation.reachedThreshold(previousIdle: 28_799, currentIdle: 28_799.8, elapsed: 1, threshold: eightHours), "approaching without input")
        expect(IdleEvaluation.reachedThreshold(previousIdle: 50, currentIdle: 0.5, elapsed: 29_000, threshold: eightHours), "sleep followed by input")
        expect(IdleEvaluation.reachedThreshold(previousIdle: 0.1, currentIdle: 0.5, elapsed: 28_801, threshold: eightHours), "wake input exceeds pre-sleep idle")
        expect(!IdleEvaluation.reachedThreshold(previousIdle: 0.1, currentIdle: 1.1, elapsed: 1, threshold: eightHours), "idle progressed without input")
        expect(!IdleEvaluation.reachedThreshold(previousIdle: 20, currentIdle: 0.5, elapsed: 2, threshold: eightHours), "short break")
        expect(!IdleEvaluation.observedInput(previousIdle: 0.1, currentIdle: 0.1, previousCounts: [1, 2], currentCounts: [1, 2]), "unchanged counts/idle")
        expect(!IdleEvaluation.observedInput(previousIdle: 0.1, currentIdle: 0.5, previousCounts: [1, 2], currentCounts: [1, 2]), "rising idle, same counts")
        expect(IdleEvaluation.observedInput(previousIdle: 0.1, currentIdle: 0.5, previousCounts: [1, 2], currentCounts: [2, 2]), "event count changed")
        expect(IdleEvaluation.observedInput(previousIdle: 0.5, currentIdle: 0.1, previousCounts: [1, 2], currentCounts: [1, 2]), "idle dropped")
        expect(!IdleEvaluation.observedInput(previousIdle: 3, currentIdle: 3.1, previousCounts: [1], currentCounts: [2]), "stale idle >= 3")
    }

    static func testTypingMetricsAndPrompts() {
        expect(TypingMetrics.computeFinalWPM(correctChars: 75, durationSeconds: 15) == 60, "75 chars in 15s is 60 WPM")
        expect(TypingMetrics.computeFinalWPM(correctChars: 0, durationSeconds: 15) == 0, "0 chars is 0 WPM")
        expect(TypingMetrics.computeWPM(correctChars: 5, elapsedSeconds: 0.1) == 120, "floor prevents early WPM spike")
        expect(TypingMetrics.computeAccuracy(correctAttempts: 18, attempts: 20) == 90, "18/20 is 90%")
        expect(TypingMetrics.computeAccuracy(correctAttempts: 0, attempts: 0) == 0, "0 attempts is 0%")

        var rng = SeededRNG(state: 42)
        let words = TypingPromptGenerator.makeWords(count: 60, using: &rng)
        expect(words.count == 60, "generates requested word count")
        for i in 1..<words.count {
            expect(words[i] != words[i - 1], "avoids immediate duplicate word")
        }
    }

    static func testTypingLineLayoutSlidingWindow() {
        let words = TypingPromptGenerator.makeWords(count: 80)
        let joined = Array(words.joined(separator: " "))
        let lines = TypingLineLayout.wrap(words: words, maxCharsPerLine: 48)
        expect(lines.count >= 6, "wraps 80 words into multiple lines")
        expect(lines.first!.startIndex == 0, "first line starts at 0")
        expect(lines.last!.endIndex == joined.count, "last line ends at total prompt length")

        for i in 0..<lines.count {
            let line = lines[i]
            expect(line.displayEndIndex - line.startIndex <= 48, "line \(i) fits maxCharsPerLine")
            expect(line.displayEndIndex <= line.endIndex, "displayEnd <= end")
            if i + 1 < lines.count {
                expect(line.endIndex == lines[i + 1].startIndex, "contiguous lines without dropped characters")
                expect(joined[line.displayEndIndex] == " ", "wrap boundary is a space")
            }
        }

        // Line 0 and line 1 keep window anchored at 0 (lines 0, 1, 2).
        let w0 = TypingLineLayout.visibleWindow(lines: lines, position: 0, visibleCount: 3)
        expect(w0.firstVisibleLine == 0 && w0.currentLineIndex == 0 && w0.lines.count == 3, "line 0 shows 0..2")
        let w1 = TypingLineLayout.visibleWindow(lines: lines, position: lines[1].startIndex + 5, visibleCount: 3)
        expect(w1.firstVisibleLine == 0 && w1.currentLineIndex == 1 && w1.lines.count == 3, "line 1 still shows 0..2")

        // Moving into line 2 shifts up by exactly 1 full line (lines 1, 2, 3) and stays stable across the whole line.
        let w2Start = TypingLineLayout.visibleWindow(lines: lines, position: lines[2].startIndex, visibleCount: 3)
        let w2End = TypingLineLayout.visibleWindow(lines: lines, position: lines[2].displayEndIndex, visibleCount: 3)
        expect(w2Start.firstVisibleLine == 1 && w2Start.currentLineIndex == 2, "line 2 shifts to 1..3")
        expect(w2End.firstVisibleLine == 1 && w2End.lines == w2Start.lines, "no mid-line jump on line 2")

        // Crossing 100+ chars at 150 WPM advances line by line without snapping backwards.
        var prevFirst = 0
        for pos in 0..<min(220, joined.count) {
            let w = TypingLineLayout.visibleWindow(lines: lines, position: pos, visibleCount: 3)
            expect(w.firstVisibleLine >= prevFirst, "window never jumps backwards at pos \(pos)")
            expect(w.firstVisibleLine - prevFirst <= 1, "window shifts at most one full line at pos \(pos)")
            prevFirst = w.firstVisibleLine
        }
    }

    static func testMathMovableCaret() {
        let url = makeTempHistoryURL()
        defer { cleanupTempHistory(url) }
        let store = HistoryStore(fileURL: url)
        let engine = SessionEngine(mode: .individual(.math), store: store, useTimer: false)
        engine.handleReturn()
        engine.setMathProblemForTesting(ArithmeticProblem(expression: "4600 + 9", answer: 4609, operation: .add))

        // Type "409", move left twice to sit between '4' and '0' (4_09), then insert '6' -> 4609 auto-advances!
        engine.handleMathDigit("4")
        engine.handleMathDigit("0")
        engine.handleMathDigit("9")
        expect(engine.answer == "409" && engine.mathCursor == 3, "typed 409 with cursor at end")
        engine.moveMathCursorLeft()
        engine.moveMathCursorLeft()
        expect(engine.mathCursor == 1, "moved caret to index 1 (4_09)")
        engine.handleMathDigit("6")
        expect(engine.mathScore == 1 && engine.answer.isEmpty && engine.mathCursor == 0, "inserting 6 at 4_09 auto-advances on 4609")

        // Test Home, End, Backspace, and forward Delete.
        engine.setMathProblemForTesting(ArithmeticProblem(expression: "100 + 23", answer: 123, operation: .add))
        engine.handleMathDigit("1")
        engine.handleMathDigit("9")
        engine.handleMathDigit("2")
        engine.handleMathDigit("3")
        engine.moveMathCursorToStart()
        expect(engine.mathCursor == 0, "Home moves caret to 0")
        engine.moveMathCursorRight()
        expect(engine.mathCursor == 1, "Right moves caret to 1")
        engine.handleMathDelete()
        expect(engine.mathScore == 2 && engine.answer.isEmpty && engine.mathCursor == 0, "forward Delete removes 9 and auto-advances on 123")

        // End + Backspace removes last digit safely.
        engine.setMathProblemForTesting(ArithmeticProblem(expression: "50 + 50", answer: 100, operation: .add))
        engine.handleMathDigit("1")
        engine.handleMathDigit("0")
        engine.moveMathCursorToStart()
        engine.moveMathCursorToEnd()
        expect(engine.mathCursor == 2, "End moves caret to answer.count")
        engine.handleMathBackspace()
        expect(engine.answer == "1" && engine.mathCursor == 1, "Backspace deletes before caret")
    }

    static func testMathProblems() {
        var rng = SeededRNG(state: 7)
        for op in MathOperation.allCases {
            let p = ArithmeticProblem.make(operation: op, using: &rng)
            expect(p.operation == op, "respects requested operation")
            expect(p.answer > 0, "positive integer answer")
            expect(p.expression.contains(op.symbol), "expression contains symbol \(op.symbol)")
        }
    }

    static func testTriviaBankAndAliases() {
        let validTiers = Set(TriviaTier.allCases.map(\.rawValue))
        expect(TriviaBank.all.count >= 25, "trivia bank has enough variety (\(TriviaBank.all.count))")
        var ids = Set<String>()
        for prompt in TriviaBank.all {
            expect(!ids.contains(prompt.id), "duplicate trivia id \(prompt.id)")
            ids.insert(prompt.id)
            expect(!prompt.answers.isEmpty, "prompt \(prompt.id) has answers")
            var hasStandout = false
            for ans in prompt.answers {
                expect(!ans.canonical.isEmpty, "empty canonical in \(prompt.id)")
                expect(validTiers.contains(ans.rarity), "invalid tier \(ans.rarity) in \(prompt.id): \(ans.canonical)")
                if ans.rarity == TriviaTier.standout.rawValue { hasStandout = true }
            }
            expect(hasStandout, "prompt \(prompt.id) must have a Standout (100) answer")
        }

        let geo = TriviaBank.all.first { $0.id == "geo-landlocked-sa" }!
        let m1 = geo.evaluate(input: "  czech republic! ")
        expect(m1.accepted && m1.canonical == "Czechia" && m1.rarity == 30 && m1.tier == .solid, "alias Czech Republic maps to Czechia (Solid 30)")

        let cheese = TriviaBank.all.first { $0.id == "food-soft-cheese" }!
        let m2 = cheese.evaluate(input: "gruyere")
        expect(m2.accepted && m2.canonical == "Gruyère" && m2.rarity == 60 && m2.tier == .rare, "diacritic folding matches Gruyère (Rare 60)")

        let shakespeare = TriviaBank.all.first { $0.id == "lit-shakespeare" }!
        let m3 = shakespeare.evaluate(input: "Tempest")
        expect(m3.accepted && m3.canonical == "The Tempest", "leading article normalization matches The Tempest")

        let miss = geo.evaluate(input: "Atlantis")
        expect(!miss.accepted && miss.canonical == nil && miss.rarity == 0 && miss.tier == nil, "unknown answer rejected")

        let tech = TriviaBank.all.first { $0.id == "tech-language" }!
        let cMatch = tech.evaluate(input: "C")
        let cppMatch = tech.evaluate(input: "C++")
        let csharpMatch = tech.evaluate(input: "C#")
        expect(cMatch.accepted && cMatch.canonical == "C" && cMatch.rarity == 15, "C matches C (Too Clever 15)")
        expect(cppMatch.accepted && cppMatch.canonical == "C++" && cppMatch.rarity == 15, "C++ matches C++, not C")
        expect(!csharpMatch.accepted, "C# is not falsely accepted as C")

        let reptiles = TriviaBank.all.first { $0.id == "nat-reptile" }!
        expect(!reptiles.evaluate(input: "Tuatara").accepted, "tuatara removed from lizard/snake/crocodilian prompt")

        let kCountries = TriviaBank.all.first { $0.id == "geo-starts-with-k" }!
        expect(!kCountries.evaluate(input: "South Korea").accepted, "South Korea removed from starts-with-K prompt")
    }

    static func testTriviaFuzzyMatchingAndRanking() {
        let geo = TriviaBank.all.first { $0.id == "geo-landlocked-sa" }!
        let typo = geo.evaluate(input: "Swizerland")
        expect(typo.accepted && typo.canonical == "Switzerland" && typo.matchedViaTypo, "minor typo matches Switzerland")

        let boardGames = TriviaBank.all.first { $0.id == "game-board-classic" }!
        expect(!boardGames.evaluate(input: "Io").accepted, "short 2-char guess Io does not fuzzy match Go")

        let trees = TriviaBank.all.first { $0.id == "nat-tree-species" }!
        expect(!trees.evaluate(input: "male").accepted, "4-char input male does not fuzzy match 5-char Maple")

        let whales = TriviaBank.all.first { $0.id == "nat-whale" }!
        expect(!whales.evaluate(input: "mink").accepted, "4-char input mink does not fuzzy match 5-char Minke")

        // Ranked list is strictly descending by points, alphabetical within each tier.
        let ranked = geo.rankedChoices
        expect(!ranked.isEmpty && ranked.first!.points == 100, "ranked list starts with Standout (100)")
        for i in 1..<ranked.count {
            let prev = ranked[i - 1]
            let curr = ranked[i]
            expect(prev.points >= curr.points, "ranked list descending by tier points")
            if prev.points == curr.points {
                expect(prev.canonical.localizedCaseInsensitiveCompare(curr.canonical) != .orderedDescending, "alphabetical within tier")
            }
        }
    }

    static func testTriviaSelectorAvoidsRecentRepeats() {
        let miniBank = (0..<10).map { i in
            TriviaPrompt(
                id: "p\(i)",
                category: "Test",
                prompt: "Prompt \(i)",
                answers: [TriviaAnswer(canonical: "Answer", aliases: [], rarity: 50)]
            )
        }
        var rng = SeededRNG(state: 99)
        let firstRun = TriviaSelector.select(from: miniBank, count: 7, recentIds: [], using: &rng)
        expect(firstRun.count == 7, "picks 7 prompts")
        expect(Set(firstRun.map(\.id)).count == 7, "all 7 prompts distinct")

        let recent = firstRun.map(\.id)
        let secondRun = TriviaSelector.select(from: miniBank, count: 7, recentIds: recent, using: &rng)
        expect(secondRun.count == 7, "still picks 7 prompts when bank partially exhausted")
        expect(Set(secondRun.map(\.id)).count == 7, "still distinct on refill")
        let remainingFresh = Set(miniBank.map(\.id)).subtracting(recent)
        expect(remainingFresh.isSubset(of: Set(secondRun.map(\.id))), "prioritizes unplayed prompts before repeating")
    }

    static func testLaunchAndSkipRules() {
        expect(SessionRules.launchMode(from: ["Cue"]) == .manual, "manual launch default")
        expect(SessionRules.launchMode(from: ["Cue", "--auto-warmup"]) == .idleTrigger, "auto-warmup argument parsed")
        expect(SessionRules.skipOutcome(for: .manual) == .returnToHub, "manual skip returns to hub")
        expect(SessionRules.skipOutcome(for: .idleTrigger) == .closeApp, "idle trigger skip closes app")
    }

    static func testFullWarmupTransitionsAndHistory() {
        let url = makeTempHistoryURL()
        defer { cleanupTempHistory(url) }
        let store = HistoryStore(fileURL: url)
        let clock = TestClock()
        var returnedToHub = 0
        var closedApp = 0

        let engine = SessionEngine(
            mode: .warmup(launchMode: .idleTrigger),
            store: store,
            nowProvider: { clock.now },
            useTimer: false,
            onReturnToHub: { returnedToHub += 1 },
            onCloseApp: { closedApp += 1 }
        )

        expect(engine.phase == .typing(slot: 0), "warmup starts at typing 1")
        expect(!engine.running, "typing 1 timer stopped before keystroke")

        // Type first 10 exact characters of typing 1.
        let p1 = engine.promptCharacters
        for ch in p1.prefix(10) {
            engine.handleTypingCharacter(ch)
            clock.advance(0.5)
        }
        expect(engine.running, "typing 1 started on first keystroke")
        expect(engine.liveWPM > 0, "live WPM updated during typing")
        engine.forceFinishRoundForTesting()

        guard case .typingResult(let slot0, let m0) = engine.phase else {
            expect(false, "expected typingResult for slot 0")
            return
        }
        expect(slot0 == 0 && m0.correctChars == 10 && m0.accuracy == 100, "typing 1 metrics saved and displayed")
        expect(store.data.rounds.count == 1, "typing 1 persisted immediately")

        // Return activates Continue.
        engine.handleReturn()
        expect(engine.phase == .typing(slot: 1), "moves to typing 2 after Continue")
        expect(!engine.running, "typing 2 waits for input")

        // Complete typing 2.
        for ch in engine.promptCharacters.prefix(5) {
            engine.handleTypingCharacter(ch)
            clock.advance(0.5)
        }
        engine.forceFinishRoundForTesting()
        guard case .typingResult(let slot1, _) = engine.phase, slot1 == 1 else {
            expect(false, "expected typingResult for slot 1")
            return
        }
        expect(store.data.rounds.count == 2, "typing 2 persisted immediately")

        engine.continueAfterTypingResult()
        expect(engine.phase == .math && !engine.running, "math waits for Return")
        engine.handleReturn()
        expect(engine.running, "math started on Return")

        // Solve 1 math problem via digits.
        let targetAnswer = String(engine.problem.answer)
        clock.advance(2.4)
        for ch in targetAnswer {
            engine.handleMathDigit(ch)
        }
        expect(engine.mathScore == 1, "math auto-advances on correct answer")
        expect(engine.mathAttempts.count == 1 && engine.mathAttempts[0].responseTimeMs == 2400, "math records response time")
        let lastProb = engine.problem
        let partialInput = "99"
        engine.setMathProblemForTesting(lastProb)
        engine.handleMathDigit("9")
        engine.handleMathDigit("9")
        engine.forceFinishRoundForTesting()

        guard case .mathResult(_, let revealedProblem, let revealedInput) = engine.phase else {
            expect(false, "expected mathResult after math timer expires")
            return
        }
        expect(revealedProblem == lastProb && revealedInput == partialInput, "mathResult reveals last problem and partial input")
        expect(store.data.rounds.count == 3, "math persisted immediately")
        expect(store.data.completedWarmups.isEmpty, "full warmup not counted before trivia")

        engine.handleReturn()
        expect(engine.phase == .triviaReady, "Return/Continue advances from mathResult to triviaReady")

        engine.startTrivia()
        for idx in 0..<SessionRules.triviaPromptsPerRound {
            guard case .trivia(let currentIdx) = engine.phase, currentIdx == idx else {
                expect(false, "expected trivia prompt \(idx)")
                return
            }
            let prompt = engine.triviaPrompts[idx]
            engine.triviaInput = prompt.answers.first!.canonical
            clock.advance(1.5)
            engine.submitTriviaAnswer()
            guard case .triviaFeedback(let item, _) = engine.phase else {
                expect(false, "expected triviaFeedback after submit")
                return
            }
            expect(item.matchedCanonical == prompt.answers.first!.canonical, "trivia feedback matches canonical")
            engine.continueAfterTriviaFeedback()
        }

        expect(engine.phase == .summary, "reaches summary after trivia")
        expect(store.data.rounds.count == 4, "all 4 rounds persisted")
        expect(store.data.completedWarmups.count == 1, "full warmup counted once all 4 rounds finish")
        expect(store.data.recentTriviaPromptIds.count == 7, "recent trivia ids updated")

        // Reload from disk to verify persistence.
        let reloaded = HistoryStore(fileURL: url)
        expect(reloaded.data.rounds.count == 4 && reloaded.data.completedWarmups.count == 1, "reloaded history matches")

        // Results Back to Hub and no auto-close.
        expect(closedApp == 0 && returnedToHub == 0, "summary does not auto-close")
        engine.backToHub()
        expect(returnedToHub == 1, "Back to Hub triggers callback")
    }

    static func testSkipSavesCompletedRoundsWithoutFullWarmup() {
        let url = makeTempHistoryURL()
        defer { cleanupTempHistory(url) }
        let store = HistoryStore(fileURL: url)
        var returnedToHub = 0
        var closedApp = 0

        let manualEngine = SessionEngine(
            mode: .warmup(launchMode: .manual),
            store: store,
            useTimer: false,
            onReturnToHub: { returnedToHub += 1 },
            onCloseApp: { closedApp += 1 }
        )
        for ch in manualEngine.promptCharacters.prefix(5) {
            manualEngine.handleTypingCharacter(ch)
        }
        manualEngine.forceFinishRoundForTesting()
        manualEngine.continueAfterTypingResult()
        for ch in manualEngine.promptCharacters.prefix(5) {
            manualEngine.handleTypingCharacter(ch)
        }
        manualEngine.forceFinishRoundForTesting()
        manualEngine.continueAfterTypingResult()
        // Skip during math.
        manualEngine.confirmSkip()
        expect(returnedToHub == 1 && closedApp == 0, "manual skip returns to hub")
        expect(store.data.rounds.count == 2, "finished typing rounds kept after skip")
        expect(store.data.completedWarmups.isEmpty, "skipped warmup is not counted as complete")

        // Idle trigger skip closes app.
        let autoEngine = SessionEngine(
            mode: .warmup(launchMode: .idleTrigger),
            store: store,
            useTimer: false,
            onReturnToHub: { returnedToHub += 1 },
            onCloseApp: { closedApp += 1 }
        )
        autoEngine.confirmSkip()
        expect(closedApp == 1, "idle trigger skip closes app")
    }

    static func testIndividualPlayAndHistoryFilters() {
        let url = makeTempHistoryURL()
        defer { cleanupTempHistory(url) }
        let store = HistoryStore(fileURL: url)
        let now = Date()
        let old = Calendar.current.date(byAdding: .day, value: -45, to: now)!

        let engine = SessionEngine(mode: .individual(.typing), store: store, nowProvider: { now }, useTimer: false)
        for ch in engine.promptCharacters.prefix(5) {
            engine.handleTypingCharacter(ch)
        }
        engine.forceFinishRoundForTesting()
        expect(store.data.rounds.count == 1 && store.data.rounds[0].origin == .individual, "individual round tagged")
        expect(store.data.completedWarmups.isEmpty, "individual play does not count as full warmup")

        store.recordRound(
            RoundRecord.mathRecord(
                timestamp: old,
                origin: .warmup,
                warmupSessionId: UUID(),
                summary: MathRoundSummary(score: 10, durationSeconds: 120, attempts: [])
            )
        )

        expect(store.filteredRounds(range: .month, origin: .all, now: now).count == 1, "30-day default excludes 45-day round")
        expect(store.filteredRounds(range: .quarter, origin: .all, now: now).count == 2, "90-day includes both")
        expect(store.filteredRounds(range: .all, origin: .warmup, now: now).count == 1, "warmup filter matches warmup only")
        expect(store.filteredRounds(range: .all, origin: .individual, now: now).count == 1, "individual filter matches individual only")
    }

    static func testSkipAlertPausesTimer() {
        let url = makeTempHistoryURL()
        defer { cleanupTempHistory(url) }
        let store = HistoryStore(fileURL: url)
        let clock = TestClock()
        let engine = SessionEngine(mode: .warmup(launchMode: .manual), store: store, nowProvider: { clock.now }, useTimer: false)

        engine.handleTypingCharacter(engine.promptCharacters[0])
        clock.advance(5)
        engine.tick()
        expect(engine.remaining == 10, "5s elapsed leaves 10s")

        engine.showingSkip = true
        clock.advance(30)
        engine.tick()
        expect(engine.phase == .typing(slot: 0) && engine.remaining == 10, "timer frozen while skip alert open")

        engine.showingSkip = false
        expect(engine.remaining == 10, "remaining time preserved after closing skip alert")
        clock.advance(10)
        engine.tick()
        guard case .typingResult(let slot, _) = engine.phase, slot == 0 else {
            expect(false, "typing round finishes after remaining 10s elapses")
            return
        }
    }

    static func testTypingAndMathBackspaceAndLiveTick() {
        let url = makeTempHistoryURL()
        defer { cleanupTempHistory(url) }
        let store = HistoryStore(fileURL: url)
        let clock = TestClock()
        let engine = SessionEngine(mode: .warmup(launchMode: .manual), store: store, nowProvider: { clock.now }, useTimer: false)

        let p = engine.promptCharacters
        for ch in p.prefix(6) {
            engine.handleTypingCharacter(ch)
        }
        engine.handleTypingBackspace()
        expect(engine.typingCharacters.count == 5, "typing backspace removes last character")
        clock.advance(6)
        engine.tick()
        expect(engine.liveWPM == 10, "live WPM recomputed on tick (5 chars in 6s = 10 WPM)")

        engine.forceFinishRoundForTesting()
        engine.continueAfterTypingResult()
        for ch in engine.promptCharacters.prefix(5) {
            engine.handleTypingCharacter(ch)
        }
        engine.forceFinishRoundForTesting()
        engine.continueAfterTypingResult()
        engine.handleReturn()

        engine.handleMathDigit("9")
        engine.handleMathDigit("8")
        engine.handleMathBackspace()
        expect(engine.answer == "9", "math backspace removes last digit")
    }

    static func testTriviaRetryUntilAcceptedAndTimeout() {
        let url = makeTempHistoryURL()
        defer { cleanupTempHistory(url) }
        let store = HistoryStore(fileURL: url)
        let clock = TestClock()

        let engine = SessionEngine(mode: .individual(.trivia), store: store, nowProvider: { clock.now }, useTimer: false)
        engine.startTrivia()

        // Empty submit is ignored and keeps timer running.
        engine.triviaInput = "   "
        engine.submitTriviaAnswer()
        guard case .trivia(let idx0) = engine.phase, idx0 == 0 else {
            expect(false, "empty submit keeps player on prompt")
            return
        }
        expect(engine.triviaInlineMessage == nil && engine.triviaWrongAttempts.isEmpty, "empty submit records no error")

        // Wrong answer warns inline and keeps timer ticking (no 0 lock-in).
        engine.triviaInput = "asdfghjkl"
        clock.advance(4)
        engine.submitTriviaAnswer()
        engine.tick()
        guard case .trivia(let idx1) = engine.phase, idx1 == 0, engine.running else {
            expect(false, "wrong answer keeps prompt active and timer running")
            return
        }
        expect(engine.remaining == 21, "timer kept running across wrong guess")
        expect(engine.triviaInlineMessage?.contains("isn’t on the list") == true, "inline miss message shown")
        expect(engine.triviaWrongAttempts.count == 1, "wrong attempt recorded")

        // Duplicate wrong guess gets specific note.
        engine.submitTriviaAnswer()
        expect(engine.triviaInlineMessage?.contains("Already tried") == true, "duplicate wrong guess flagged")
        expect(engine.triviaWrongAttempts.count == 1, "duplicate wrong guess not double-counted")

        // Valid answer locks in with tier + full ranked answer list.
        let validAnswer = engine.triviaPrompts[0].answers.first!
        engine.triviaInput = validAnswer.canonical
        clock.advance(2)
        engine.submitTriviaAnswer()
        guard case .triviaFeedback(let item, _) = engine.phase else {
            expect(false, "accepted answer moves to triviaFeedback")
            return
        }
        expect(item.matchedCanonical == validAnswer.canonical, "matches canonical")
        expect(item.resolvedTier == validAnswer.tier && item.rarity == validAnswer.tier.points, "scores exact tier points")
        expect(item.allAnswers == nil, "allAnswers omitted from persisted item to keep history.json compact")
        expect(item.wrongAttempts == ["asdfghjkl"], "previous wrong attempts preserved on item")
    }

    static func testTriviaTypoTwoStepConfirm() {
        let url = makeTempHistoryURL()
        defer { cleanupTempHistory(url) }
        let store = HistoryStore(fileURL: url)
        let clock = TestClock()

        let shakespeare = TriviaBank.all.first { $0.id == "lit-shakespeare" }!
        let winter = TriviaBank.all.first { $0.id == "sport-olympic-winter" }!
        let math = TriviaBank.all.first { $0.id == "sci-math-branch" }!

        // Shorthand aliases accept directly without typo flag.
        let rj = shakespeare.evaluate(input: "R&J")
        expect(rj.accepted && rj.canonical == "Romeo and Juliet" && !rj.matchedViaTypo, "R&J alias accepts directly")
        let midsummer = shakespeare.evaluate(input: "midsummer")
        expect(midsummer.accepted && midsummer.canonical == "A Midsummer Night's Dream" && !midsummer.matchedViaTypo, "Midsummer alias accepts directly")
        let muchAdo = shakespeare.evaluate(input: "much ado")
        expect(muchAdo.accepted && muchAdo.canonical == "Much Ado About Nothing" && !muchAdo.matchedViaTypo, "Much Ado alias accepts directly")
        let xc = winter.evaluate(input: "xc skiing")
        expect(xc.accepted && xc.canonical == "Cross-Country Skiing" && !xc.matchedViaTypo, "XC Skiing alias accepts directly")
        let diffEq = math.evaluate(input: "diff eq")
        expect(diffEq.accepted && diffEq.canonical == "Differential Equations" && !diffEq.matchedViaTypo, "Diff Eq alias accepts directly")

        // Deterministic prompt order using a custom 1-prompt bank for each scenario.
        let singleEngine = SessionEngine(
            mode: .individual(.trivia),
            store: store,
            durations: RoundDurations(typing: 15, math: 120, triviaPerPrompt: 25, triviaPromptCount: 1),
            bank: [shakespeare],
            nowProvider: { clock.now },
            useTimer: false
        )
        singleEngine.startTrivia()

        // 1. Typo triggers two-step confirm, swaps input, keeps timer ticking, logs no wrong attempt.
        singleEngine.triviaInput = "Tempst"
        clock.advance(3)
        singleEngine.submitTriviaAnswer()
        singleEngine.tick()
        guard case .trivia(let idx) = singleEngine.phase, idx == 0 else {
            expect(false, "typo must wait for confirmation instead of locking in")
            return
        }
        expect(singleEngine.triviaInput == "The Tempest", "input swapped to canonical answer")
        expect(singleEngine.triviaPendingCorrection?.raw == "Tempst", "pending correction stores original raw guess")
        expect(singleEngine.triviaInlineMessage == "“Tempst” → “The Tempest” — submit again to confirm · or edit", "confirm prompt shown")
        expect(singleEngine.triviaWrongAttempts.isEmpty, "typo suggestion does not log a wrong attempt")
        expect(singleEngine.remaining == 22, "timer keeps ticking during confirm prompt")

        // 2. Editing away clears pending correction and banner.
        singleEngine.triviaInput = "Macb"
        expect(singleEngine.triviaPendingCorrection == nil && singleEngine.triviaInlineMessage == nil, "editing input clears pending correction")

        // 3. Re-submit typo then confirm accepts with original raw text and matchedViaTypo = true.
        singleEngine.triviaInput = "Tempst"
        singleEngine.submitTriviaAnswer()
        expect(singleEngine.triviaPendingCorrection != nil, "pending correction armed again")
        clock.advance(2)
        singleEngine.submitTriviaAnswer()
        guard case .triviaFeedback(let confirmed, _) = singleEngine.phase else {
            expect(false, "second submit confirms pending correction")
            return
        }
        expect(confirmed.submitted == "Tempst", "confirmed item records original typed guess")
        expect(confirmed.matchedCanonical == "The Tempest", "confirmed item matches canonical")
        expect(confirmed.matchedViaTypo == true, "confirmed item records matchedViaTypo = true")
        expect(confirmed.rarity == 60 && confirmed.resolvedTier == .rare, "confirmed item awards canonical tier points")
        expect(singleEngine.triviaPendingCorrection == nil && singleEngine.triviaInlineMessage == nil, "confirm clears pending state")

        // 4. Timeout while waiting for confirmation records timedOut = true and 0 pts.
        let timeoutEngine = SessionEngine(
            mode: .individual(.trivia),
            store: store,
            durations: RoundDurations(typing: 15, math: 120, triviaPerPrompt: 25, triviaPromptCount: 1),
            bank: [shakespeare],
            nowProvider: { clock.now },
            useTimer: false
        )
        timeoutEngine.startTrivia()
        timeoutEngine.triviaInput = "Tempst"
        timeoutEngine.submitTriviaAnswer()
        expect(timeoutEngine.triviaInput == "The Tempest", "timeout test starts with swapped canonical text")
        clock.advance(26)
        timeoutEngine.tick()
        guard case .triviaFeedback(let timedOutItem, _) = timeoutEngine.phase else {
            expect(false, "timeout during pending confirm moves to triviaFeedback")
            return
        }
        expect(timedOutItem.timedOut && timedOutItem.matchedCanonical == nil && timedOutItem.rarity == 0, "unconfirmed typo scores 0 on timeout")
        expect(timedOutItem.submitted == "Tempst", "timed-out unconfirmed typo records original raw guess")
        expect(timeoutEngine.triviaPendingCorrection == nil, "timeout clears pending correction")

        // 5. Curated alias stays instant (no confirm prompt).
        let aliasEngine = SessionEngine(
            mode: .individual(.trivia),
            store: store,
            durations: RoundDurations(typing: 15, math: 120, triviaPerPrompt: 25, triviaPromptCount: 1),
            bank: [shakespeare],
            nowProvider: { clock.now },
            useTimer: false
        )
        aliasEngine.startTrivia()
        aliasEngine.triviaInput = "R&J"
        aliasEngine.submitTriviaAnswer()
        guard case .triviaFeedback(let aliasItem, _) = aliasEngine.phase else {
            expect(false, "curated alias accepts immediately without confirm step")
            return
        }
        expect(aliasItem.matchedCanonical == "Romeo and Juliet" && aliasItem.matchedViaTypo == false, "alias records exact match without typo flag")
    }

    static func testLegacyTriviaHistoryDecode() {
        let json = """
        {
          "completedWarmups": [],
          "recentTriviaPromptIds": ["old-1"],
          "rounds": [
            {
              "id": "BA64A32B-C261-42BC-A70E-571120D16A12",
              "kind": "trivia",
              "origin": "individual",
              "timestamp": "2026-12-30T04:25:38Z",
              "trivia": {
                "durationPerPrompt": 25,
                "totalScore": 46,
                "items": [
                  {
                    "category": "Literature",
                    "examples": ["Timon of Athens"],
                    "matchedCanonical": "The Tempest",
                    "prompt": "Name a play by William Shakespeare",
                    "promptId": "lit-shakespeare",
                    "rarity": 46,
                    "responseTimeMs": 5000,
                    "submitted": "Tempest",
                    "timedOut": false
                  }
                ]
              }
            }
          ]
        }
        """
        let url = makeTempHistoryURL()
        defer { cleanupTempHistory(url) }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(json.utf8).write(to: url)
        let store = HistoryStore(fileURL: url)
        expect(store.data.rounds.count == 1, "legacy trivia history decodes cleanly")
        let item = store.data.rounds[0].trivia?.items[0]
        expect(item?.resolvedTier == .rare, "legacy rarity 46 maps cleanly to .rare tier")
        expect(item?.allAnswers == nil && item?.wrongAttempts == nil, "missing v1.1 fields stay nil cleanly")
    }

    static func testTriviaTimeoutAndCompletionDedup() {
        let url = makeTempHistoryURL()
        defer { cleanupTempHistory(url) }
        let store = HistoryStore(fileURL: url)
        let clock = TestClock()

        let engine = SessionEngine(mode: .individual(.trivia), store: store, nowProvider: { clock.now }, useTimer: false)
        engine.startTrivia()
        clock.advance(26)
        engine.tick()
        guard case .triviaFeedback(let item, _) = engine.phase else {
            expect(false, "expected triviaFeedback on timeout")
            return
        }
        expect(item.timedOut && item.matchedCanonical == nil && item.rarity == 0, "trivia timeout marks timedOut with 0 rarity")

        // Incomplete warmup completion must be rejected.
        let sid = UUID()
        store.recordRound(
            RoundRecord.typingRecord(
                origin: .warmup,
                warmupSessionId: sid,
                slot: 0,
                metrics: TypingMetrics(wordsPerMinute: 50, accuracy: 95, correctChars: 60, attempts: 63, durationSeconds: 15)
            )
        )
        store.recordWarmupCompletion(sessionId: sid)
        expect(store.data.completedWarmups.isEmpty, "incomplete session cannot record warmup completion")

        // Deduplication check.
        store.recordRound(
            RoundRecord.typingRecord(
                origin: .warmup,
                warmupSessionId: sid,
                slot: 1,
                metrics: TypingMetrics(wordsPerMinute: 55, accuracy: 96, correctChars: 66, attempts: 68, durationSeconds: 15)
            )
        )
        store.recordRound(
            RoundRecord.mathRecord(
                origin: .warmup,
                warmupSessionId: sid,
                summary: MathRoundSummary(score: 12, durationSeconds: 120, attempts: [
                    MathAttemptRecord(operation: .add, responseTimeMs: 1200, expression: "2 + 3", answer: 5)
                ])
            )
        )
        store.recordRound(
            RoundRecord.triviaRecord(
                origin: .warmup,
                warmupSessionId: sid,
                summary: TriviaRoundSummary(items: [], totalScore: 100, durationPerPrompt: 25)
            )
        )
        store.recordWarmupCompletion(sessionId: sid)
        store.recordWarmupCompletion(sessionId: sid)
        expect(store.data.completedWarmups.count == 1, "warmup completion deduplicated")

        let reloaded = HistoryStore(fileURL: url)
        expect(reloaded.data.rounds.contains { $0.math?.attempts.first?.responseTimeMs == 1200 }, "math attempts survive reload")
    }

    static func testHistoryCorruptRecovery() {
        let url = makeTempHistoryURL()
        defer { cleanupTempHistory(url) }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? Data("not valid json".utf8).write(to: url)
        let store = HistoryStore(fileURL: url)
        expect(store.data.rounds.isEmpty && store.data.completedWarmups.isEmpty, "corrupt file recovers to empty store")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        expect(files.contains { $0.hasPrefix("history.corrupt-") }, "corrupt file backed up before continuing")
    }

    static func testLegacyHistoryMigration() {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cue-migration-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let legacyURL = root.appendingPathComponent("Brain Warmup/history.json")
        let targetURL = root.appendingPathComponent("Cue/history.json")

        let legacyStore = HistoryStore(fileURL: legacyURL, legacyURL: nil)
        legacyStore.recordRound(
            RoundRecord.typingRecord(
                origin: .warmup,
                warmupSessionId: UUID(),
                slot: 0,
                metrics: TypingMetrics(wordsPerMinute: 149, accuracy: 100, correctChars: 186, attempts: 186, durationSeconds: 15)
            )
        )

        let migrated = HistoryStore.migrateLegacyHistoryIfNeeded(from: legacyURL, to: targetURL)
        expect(migrated, "copies legacy history when target is missing")
        let loaded = HistoryStore(fileURL: targetURL, legacyURL: nil)
        expect(loaded.data.rounds.count == 1 && loaded.data.rounds[0].typing?.wordsPerMinute == 149, "migrated data matches")

        let secondAttempt = HistoryStore.migrateLegacyHistoryIfNeeded(from: legacyURL, to: targetURL)
        expect(!secondAttempt, "does not overwrite existing Cue history")
    }
}
