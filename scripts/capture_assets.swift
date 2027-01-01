import AppKit
import Foundation
import SwiftUI

private final class CaptureClock {
    var now: Date
    init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        self.now = start
    }
    func advance(_ seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}

@MainActor
@main
enum CaptureAssets {
    static let logicalSize = CGSize(width: 1020, height: 680)
    static let scale: CGFloat = 4.0 // 4080 x 2720 (4K+ Retina)

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let outputPath = CommandLine.arguments.dropFirst().first ?? "assets"
        let outputDir = URL(fileURLWithPath: outputPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("cue-capture-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        try? FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        let store = makeSampleStore(in: tempRoot)

        // 1. Hub (Warm-up tab)
        let hubController = AppController(store: store, initialLaunchMode: .manual, onCloseApp: {})
        hubController.tab = .warmup
        render(HubView(controller: hubController), to: outputDir.appendingPathComponent("hub.png"))

        // 2. Typing (3-line sliding window mid-round)
        let typingClock = CaptureClock()
        let typingController = AppController(store: store, initialLaunchMode: .manual, onCloseApp: {})
        let typingEngine = SessionEngine(
            mode: .individual(.typing),
            store: store,
            nowProvider: { typingClock.now },
            useTimer: false
        )
        let chars = typingEngine.promptCharacters
        let sampleLen = min(chars.count, 108)
        for i in 0..<sampleLen {
            let expected = chars[i]
            if i == 74 && expected != " " {
                typingEngine.handleTypingCharacter(expected == "e" ? "r" : "e")
            } else {
                typingEngine.handleTypingCharacter(expected)
            }
            typingClock.advance(0.088) // ~136 WPM pace
        }
        typingEngine.tick()
        typingController.activeEngine = typingEngine
        render(HubView(controller: typingController), to: outputDir.appendingPathComponent("typing.png"))

        // 3. Mental math with movable blue caret (4_08 for 64 x 72 = 4608)
        let mathStore = makeSampleStore(in: tempRoot.appendingPathComponent("math", isDirectory: true))
        let mathClock = CaptureClock()
        let mathController = AppController(store: mathStore, initialLaunchMode: .manual, onCloseApp: {})
        let mathEngine = SessionEngine(
            mode: .individual(.math),
            store: mathStore,
            nowProvider: { mathClock.now },
            useTimer: false
        )
        mathEngine.startMathIfReady()
        let warmupSolved: [(ArithmeticProblem, TimeInterval)] = [
            (ArithmeticProblem(expression: "24 + 39", answer: 63, operation: .add), 2.5),
            (ArithmeticProblem(expression: "86 − 29", answer: 57, operation: .subtract), 3.1),
            (ArithmeticProblem(expression: "12 × 14", answer: 168, operation: .multiply), 4.2),
            (ArithmeticProblem(expression: "135 ÷ 9", answer: 15, operation: .divide), 3.6)
        ]
        for (prob, dt) in warmupSolved {
            mathEngine.setMathProblemForTesting(prob)
            mathClock.advance(dt)
            for ch in String(prob.answer) {
                mathEngine.handleMathDigit(ch)
            }
        }
        mathClock.advance(28.6)
        mathEngine.setMathProblemForTesting(
            ArithmeticProblem(expression: "64 × 72", answer: 4608, operation: .multiply)
        )
        mathEngine.handleMathDigit("4")
        mathEngine.handleMathDigit("0")
        mathEngine.handleMathDigit("8")
        mathEngine.moveMathCursorLeft()
        mathEngine.moveMathCursorLeft()
        mathEngine.tick()
        mathController.activeEngine = mathEngine
        render(HubView(controller: mathController), to: outputDir.appendingPathComponent("math.png"))

        // 4. Mental math result card (revealed final equation + partial input, isolated store so history stays clean)
        let mathResultStore = makeSampleStore(in: tempRoot.appendingPathComponent("math-result", isDirectory: true))
        let mathResultClock = CaptureClock()
        let mathResultController = AppController(store: mathResultStore, initialLaunchMode: .manual, onCloseApp: {})
        let mathResultEngine = SessionEngine(
            mode: .individual(.math),
            store: mathResultStore,
            nowProvider: { mathResultClock.now },
            useTimer: false
        )
        mathResultEngine.startMathIfReady()
        let solved: [(ArithmeticProblem, TimeInterval)] = [
            (ArithmeticProblem(expression: "18 + 27", answer: 45, operation: .add), 2.1),
            (ArithmeticProblem(expression: "94 − 38", answer: 56, operation: .subtract), 3.4),
            (ArithmeticProblem(expression: "12 × 13", answer: 156, operation: .multiply), 4.2),
            (ArithmeticProblem(expression: "144 ÷ 12", answer: 12, operation: .divide), 2.8),
            (ArithmeticProblem(expression: "57 + 68", answer: 125, operation: .add), 3.0),
            (ArithmeticProblem(expression: "81 − 47", answer: 34, operation: .subtract), 3.6),
            (ArithmeticProblem(expression: "15 × 14", answer: 210, operation: .multiply), 4.9),
            (ArithmeticProblem(expression: "168 ÷ 7", answer: 24, operation: .divide), 4.1),
            (ArithmeticProblem(expression: "79 + 46", answer: 125, operation: .add), 2.9),
            (ArithmeticProblem(expression: "120 − 53", answer: 67, operation: .subtract), 3.2),
            (ArithmeticProblem(expression: "16 × 11", answer: 176, operation: .multiply), 3.8),
            (ArithmeticProblem(expression: "192 ÷ 8", answer: 24, operation: .divide), 4.5),
            (ArithmeticProblem(expression: "48 + 75", answer: 123, operation: .add), 2.7),
            (ArithmeticProblem(expression: "105 − 49", answer: 56, operation: .subtract), 3.5),
            (ArithmeticProblem(expression: "19 × 7", answer: 133, operation: .multiply), 3.7),
            (ArithmeticProblem(expression: "225 ÷ 9", answer: 25, operation: .divide), 4.0)
        ]
        for (prob, dt) in solved {
            mathResultEngine.setMathProblemForTesting(prob)
            mathResultClock.advance(dt)
            for ch in String(prob.answer) {
                mathResultEngine.handleMathDigit(ch)
            }
        }
        mathResultEngine.setMathProblemForTesting(
            ArithmeticProblem(expression: "14 × 19", answer: 266, operation: .multiply)
        )
        mathResultEngine.handleMathDigit("2")
        mathResultEngine.handleMathDigit("6")
        mathResultEngine.forceFinishRoundForTesting()
        mathResultController.activeEngine = mathResultEngine
        render(HubView(controller: mathResultController), to: outputDir.appendingPathComponent("math-result.png"))

        // 5. Trivia two-step typo confirm ("clavicl" -> "Clavicle", shown as 1/7)
        let bonesPrompt = TriviaBank.all.first { $0.id == "sci-human-bone" }!
        let fillerPrompts = Array(TriviaBank.all.filter { $0.id != "sci-human-bone" && $0.id != "food-citrus" }.prefix(6))
        let confirmBank = [bonesPrompt] + fillerPrompts
        let confirmClock = CaptureClock()
        let confirmStore = makeSampleStore(in: tempRoot.appendingPathComponent("trivia-confirm", isDirectory: true))
        let confirmController = AppController(store: confirmStore, initialLaunchMode: .manual, onCloseApp: {})
        let confirmEngine = SessionEngine(
            mode: .individual(.trivia),
            store: confirmStore,
            durations: RoundDurations(typing: 15, math: 120, triviaPerPrompt: 25, triviaPromptCount: 7),
            bank: confirmBank,
            nowProvider: { confirmClock.now },
            useTimer: false
        )
        confirmEngine.startTrivia()
        while confirmEngine.currentTriviaPrompt?.id != "sci-human-bone" {
            confirmEngine.triviaInput = confirmEngine.currentTriviaPrompt!.answers[0].canonical
            confirmEngine.submitTriviaAnswer()
            if case .triviaFeedback = confirmEngine.phase {
                confirmEngine.continueAfterTriviaFeedback()
            } else {
                break
            }
        }
        guard confirmEngine.currentTriviaPrompt?.id == "sci-human-bone" else {
            fputs("ERROR: failed to reach sci-human-bone prompt\n", stderr)
            exit(1)
        }
        confirmClock.advance(7)
        confirmEngine.triviaInput = "clavicl"
        confirmEngine.submitTriviaAnswer()
        confirmEngine.tick()
        confirmController.activeEngine = confirmEngine
        render(HubView(controller: confirmController), to: outputDir.appendingPathComponent("trivia-confirm.png"))

        // 6. Trivia 6-tier ranked feedback list ("Yuzu" -> Rare +60, YOU tag)
        let citrusPrompt = TriviaBank.all.first { $0.id == "food-citrus" }!
        let feedbackBank = [citrusPrompt] + fillerPrompts
        let feedbackClock = CaptureClock()
        let feedbackStore = makeSampleStore(in: tempRoot.appendingPathComponent("trivia-feedback", isDirectory: true))
        let feedbackController = AppController(store: feedbackStore, initialLaunchMode: .manual, onCloseApp: {})
        let feedbackEngine = SessionEngine(
            mode: .individual(.trivia),
            store: feedbackStore,
            durations: RoundDurations(typing: 15, math: 120, triviaPerPrompt: 25, triviaPromptCount: 7),
            bank: feedbackBank,
            nowProvider: { feedbackClock.now },
            useTimer: false
        )
        feedbackEngine.startTrivia()
        while feedbackEngine.currentTriviaPrompt?.id != "food-citrus",
              let other = feedbackEngine.currentTriviaPrompt,
              feedbackEngine.triviaItems.count < 6 {
            feedbackEngine.triviaInput = other.answers[0].canonical
            feedbackEngine.submitTriviaAnswer()
            if case .triviaFeedback = feedbackEngine.phase {
                feedbackEngine.continueAfterTriviaFeedback()
            } else {
                break
            }
        }
        guard feedbackEngine.currentTriviaPrompt?.id == "food-citrus" else {
            fputs("ERROR: failed to reach food-citrus prompt\n", stderr)
            exit(1)
        }
        feedbackClock.advance(6)
        feedbackEngine.triviaInput = "yuzu"
        feedbackEngine.submitTriviaAnswer()
        feedbackController.activeEngine = feedbackEngine
        render(HubView(controller: feedbackController), to: outputDir.appendingPathComponent("trivia-feedback.png"))

        // 7. History & Swift Charts (representative sample data)
        let historyController = AppController(store: store, initialLaunchMode: .manual, onCloseApp: {})
        historyController.tab = .history
        historyController.historyRange = .month
        historyController.historyOriginFilter = .all
        render(HubView(controller: historyController), to: outputDir.appendingPathComponent("history.png"))
    }

    static func render<V: View>(_ view: V, to url: URL) {
        let rect = NSRect(origin: .zero, size: logicalSize)
        let window = NSWindow(
            contentRect: rect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.backgroundColor = .white
        window.isOpaque = true
        window.hasShadow = false
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))

        let hosting = NSHostingView(
            rootView: view
                .frame(width: logicalSize.width, height: logicalSize.height)
                .background(Color.white)
        )
        hosting.frame = rect
        window.contentView = hosting
        window.display()

        // Let SwiftUI, AppKit NSTextField, NSScrollView, and Swift Charts settle.
        for _ in 0..<4 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        }
        window.displayIfNeeded()

        let pixelsW = Int(logicalSize.width * scale)
        let pixelsH = Int(logicalSize.height * scale)
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelsW,
            pixelsHigh: pixelsH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            fputs("ERROR: failed to allocate bitmap for \(url.lastPathComponent)\n", stderr)
            exit(1)
        }
        bitmap.size = logicalSize
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)

        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            fputs("ERROR: failed to encode PNG for \(url.lastPathComponent)\n", stderr)
            exit(1)
        }
        window.orderOut(nil)
        do {
            try png.write(to: url)
            print("Rendered \(url.lastPathComponent): \(bitmap.pixelsWide)x\(bitmap.pixelsHigh) (\(png.count) bytes)")
        } catch {
            fputs("ERROR: failed to write \(url.path): \(error)\n", stderr)
            exit(1)
        }
    }

    static func makeSampleStore(in dir: URL) -> HistoryStore {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("sample-history.json")
        let store = HistoryStore(fileURL: url, legacyURL: nil)
        let now = Date()
        let sessions: [(daysAgo: Double, wpm1: Int, acc1: Int, wpm2: Int, acc2: Int, mathScore: Int, triviaScore: Int)] = [
            (9.0, 121, 96, 127, 97, 14, 335),
            (6.0, 126, 97, 132, 98, 15, 415),
            (3.0, 131, 98, 138, 99, 17, 460),
            (0.2, 135, 98, 142, 99, 19, 520)
        ]
        for s in sessions {
            let sid = UUID()
            let base = now.addingTimeInterval(-s.daysAgo * 86_400)
            store.recordRound(
                RoundRecord.typingRecord(
                    timestamp: base,
                    origin: .warmup,
                    warmupSessionId: sid,
                    slot: 0,
                    metrics: TypingMetrics(wordsPerMinute: s.wpm1, accuracy: s.acc1, correctChars: s.wpm1 * 5 / 4, attempts: s.wpm1 * 5 / 4 + 2, durationSeconds: 15)
                )
            )
            store.recordRound(
                RoundRecord.typingRecord(
                    timestamp: base.addingTimeInterval(35),
                    origin: .warmup,
                    warmupSessionId: sid,
                    slot: 1,
                    metrics: TypingMetrics(wordsPerMinute: s.wpm2, accuracy: s.acc2, correctChars: s.wpm2 * 5 / 4, attempts: s.wpm2 * 5 / 4 + 1, durationSeconds: 15)
                )
            )
            let attempts = (0..<s.mathScore).map { idx -> MathAttemptRecord in
                let op = MathOperation.allCases[idx % MathOperation.allCases.count]
                let baseMs: Int
                switch op {
                case .add: baseMs = 2600
                case .subtract: baseMs = 3400
                case .multiply: baseMs = 4600
                case .divide: baseMs = 3900
                }
                return MathAttemptRecord(operation: op, responseTimeMs: baseMs + (idx % 3) * 350, expression: "6 × 7", answer: 42)
            }
            store.recordRound(
                RoundRecord.mathRecord(
                    timestamp: base.addingTimeInterval(180),
                    origin: .warmup,
                    warmupSessionId: sid,
                    summary: MathRoundSummary(score: s.mathScore, durationSeconds: 120, attempts: attempts)
                )
            )
            let triviaItems = [
                TriviaRoundResultItem(
                    promptId: "food-citrus",
                    category: "Food",
                    prompt: "Name a citrus fruit",
                    submitted: "yuzu",
                    matchedCanonical: "Yuzu",
                    rarity: 60,
                    responseTimeMs: 6200,
                    timedOut: false,
                    examples: ["Sudachi", "Calamansi", "Citron"],
                    tier: .rare,
                    wrongAttempts: nil,
                    matchedViaTypo: false,
                    allAnswers: nil
                )
            ]
            store.recordRound(
                RoundRecord.triviaRecord(
                    timestamp: base.addingTimeInterval(320),
                    origin: .warmup,
                    warmupSessionId: sid,
                    summary: TriviaRoundSummary(items: triviaItems, totalScore: s.triviaScore, durationPerPrompt: 25)
                )
            )
            store.recordWarmupCompletion(sessionId: sid, completedAt: base.addingTimeInterval(340))
        }
        return store
    }
}
