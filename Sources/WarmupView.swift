import AppKit
import SwiftUI

private struct KeyboardCapture: NSViewRepresentable {
    let engine: SessionEngine
    let active: Bool

    func makeNSView(context: Context) -> KeyView {
        let view = KeyView()
        view.onKeyDown = { [weak engine] event in
            guard let engine else { return }
            Self.dispatch(event, to: engine)
        }
        if active {
            DispatchQueue.main.async { [weak view] in
                guard let view else { return }
                view.window?.makeFirstResponder(view)
            }
        }
        return view
    }

    func updateNSView(_ view: KeyView, context: Context) {
        view.onKeyDown = { [weak engine] event in
            guard let engine else { return }
            Self.dispatch(event, to: engine)
        }
        let becameActive = active && !context.coordinator.wasActive
        let dismissedSkip = context.coordinator.wasShowingSkip && !engine.showingSkip && active
        let phaseChanged = context.coordinator.lastPhase != engine.phase && active
        let runningChanged = context.coordinator.wasRunning != engine.running && active
        if becameActive || dismissedSkip || phaseChanged || runningChanged {
            DispatchQueue.main.async { [weak view] in
                guard let view else { return }
                view.window?.makeFirstResponder(view)
            }
        }
        context.coordinator.wasActive = active
        context.coordinator.wasShowingSkip = engine.showingSkip
        context.coordinator.lastPhase = engine.phase
        context.coordinator.wasRunning = engine.running
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var wasActive = false
        var wasShowingSkip = false
        var lastPhase: SessionPhase?
        var wasRunning = false
    }

    private static func dispatch(_ event: NSEvent, to engine: SessionEngine) {
        guard !engine.showingSkip else { return }
        if event.keyCode == 36 || event.keyCode == 76 {
            if case .math = engine.phase, !engine.running {
                engine.handleReturn()
            }
            return
        }
        switch engine.phase {
        case .typing:
            if event.keyCode == 51 {
                engine.handleTypingBackspace()
            } else if let value = event.characters, value.count == 1, let ch = value.first {
                engine.handleTypingCharacter(ch)
            }
        case .math:
            switch event.keyCode {
            case 51:
                engine.handleMathBackspace()
            case 117:
                engine.handleMathDelete()
            case 123:
                engine.moveMathCursorLeft()
            case 124:
                engine.moveMathCursorRight()
            case 115:
                engine.moveMathCursorToStart()
            case 119:
                engine.moveMathCursorToEnd()
            default:
                if let value = event.characters, value.count == 1, let ch = value.first {
                    engine.handleMathDigit(ch)
                }
            }
        default:
            break
        }
    }

    final class KeyView: NSView {
        var onKeyDown: ((NSEvent) -> Void)?
        override var acceptsFirstResponder: Bool { true }
        override func keyDown(with event: NSEvent) {
            if event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                onKeyDown?(event)
            } else {
                super.keyDown(with: event)
            }
        }
        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
        }
    }
}

struct WarmupView: View {
    @ObservedObject var engine: SessionEngine
    let onPlayAgain: (() -> Void)?

    @FocusState private var triviaFieldFocused: Bool

    init(engine: SessionEngine, onPlayAgain: (() -> Void)? = nil) {
        self.engine = engine
        self.onPlayAgain = onPlayAgain
    }

    private var needsKeyboardCapture: Bool {
        switch engine.phase {
        case .typing, .math:
            return true
        case .typingResult, .mathResult, .triviaReady, .trivia, .triviaFeedback, .summary:
            return false
        }
    }

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()
            if needsKeyboardCapture {
                KeyboardCapture(engine: engine, active: needsKeyboardCapture)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            VStack(spacing: 0) {
                header
                Spacer(minLength: 24)
                content
                Spacer(minLength: 24)
                footer
            }
            .padding(.horizontal, 48)
            .padding(.vertical, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundColor(BrandTheme.ink)
        .alert(skipAlertTitle, isPresented: $engine.showingSkip) {
            Button("Keep going", role: .cancel) {}
                .keyboardShortcut(.defaultAction)
            Button(skipButtonLabel, role: .destructive) { engine.confirmSkip() }
        } message: {
            Text(skipAlertMessage)
        }
        .onChange(of: engine.phase) { newPhase in
            if case .trivia = newPhase {
                DispatchQueue.main.async { triviaFieldFocused = true }
            }
        }
        .onChange(of: engine.showingSkip) { showing in
            if !showing, case .trivia = engine.phase {
                DispatchQueue.main.async { triviaFieldFocused = true }
            }
        }
    }

    private var skipAlertTitle: String {
        engine.mode.isWarmup ? "Skip this time?" : "Leave this game?"
    }

    private var skipButtonLabel: String {
        engine.mode.isWarmup ? "Skip this time" : "Leave game"
    }

    private var skipAlertMessage: String {
        switch SessionRules.skipOutcome(for: engine.mode.launchMode) {
        case .closeApp:
            return "Any finished rounds are already saved. You can open Cue again whenever you like."
        case .returnToHub:
            return "Any finished rounds are already saved. You can start again from the hub anytime."
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text(title)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                ForEach(0..<engine.totalProgressSteps, id: \.self) { index in
                    Rectangle()
                        .fill(progressColor(index))
                        .frame(width: 9, height: 9)
                }
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 16) {
                if case .typing = engine.phase, engine.running {
                    Text("\(engine.liveWPM) WPM")
                        .foregroundColor(BrandTheme.ink)
                        .monospacedDigit()
                    Text("\(engine.liveAccuracy)%")
                        .foregroundColor(BrandTheme.muted)
                        .monospacedDigit()
                }
                if case .math = engine.phase {
                    Text("\(engine.mathScore) correct")
                        .foregroundColor(BrandTheme.muted)
                        .monospacedDigit()
                }
                if case .trivia(let index) = engine.phase {
                    Text("\(index + 1)/\(engine.triviaPrompts.count)")
                        .foregroundColor(BrandTheme.muted)
                        .monospacedDigit()
                }
                if showClock {
                    Text(timeString(engine.remaining))
                        .foregroundColor(BrandTheme.blue)
                        .monospacedDigit()
                }
            }
            .font(.system(size: 13, design: .monospaced))
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var showClock: Bool {
        switch engine.phase {
        case .typing, .math, .trivia:
            return true
        case .typingResult, .mathResult, .triviaReady, .triviaFeedback, .summary:
            return false
        }
    }

    private var title: String {
        switch engine.phase {
        case .typing(let slot):
            return engine.mode.isWarmup ? "TYPING · \(slot + 1) OF 2" : "TYPING"
        case .typingResult(let slot, _):
            return engine.mode.isWarmup ? "TYPING \(slot + 1) RESULT" : "TYPING RESULT"
        case .math:
            return "MENTAL MATH"
        case .mathResult:
            return "MATH RESULT"
        case .triviaReady:
            return "TRIVIA · READY"
        case .trivia(let index):
            return "TRIVIA · \(index + 1) OF \(engine.triviaPrompts.count)"
        case .triviaFeedback:
            return "TRIVIA"
        case .summary:
            return engine.mode.isWarmup ? "WARM-UP COMPLETE" : "ROUND COMPLETE"
        }
    }

    private func progressColor(_ index: Int) -> Color {
        if !engine.mode.isWarmup {
            if case .summary = engine.phase { return BrandTheme.paleBlue }
            return BrandTheme.blue
        }
        let current = engine.progressIndex
        if index < current { return BrandTheme.paleBlue }
        if index == current { return BrandTheme.blue }
        return BrandTheme.emptySquare
    }

    @ViewBuilder
    private var content: some View {
        switch engine.phase {
        case .typing:
            typingContent
        case .typingResult(let slot, let metrics):
            typingResultContent(slot: slot, metrics: metrics)
        case .math:
            mathContent
        case .mathResult(let summary, let lastProblem, let lastInput):
            mathResultContent(summary: summary, lastProblem: lastProblem, lastInput: lastInput)
        case .triviaReady:
            triviaReadyContent
        case .trivia:
            triviaActiveContent
        case .triviaFeedback(let item, let nextIndex):
            triviaFeedbackContent(item: item, nextIndex: nextIndex)
        case .summary:
            summaryContent
        }
    }

    private var typingContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(engine.running ? "Keep going — Backspace fixes mistakes" : "Start typing when you’re ready")
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
                Spacer()
                if engine.running {
                    Text("\(engine.liveWPM) WPM live")
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundColor(BrandTheme.blue)
                        .monospacedDigit()
                }
            }
            GeometryReader { geo in
                let maxChars = Self.maxTypingCharsPerLine(width: geo.size.width)
                let allLines = TypingLineLayout.wrap(words: engine.typingWords, maxCharsPerLine: maxChars)
                let window = TypingLineLayout.visibleWindow(
                    lines: allLines,
                    position: engine.typingCharacters.count,
                    visibleCount: 3
                )
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(window.lines, id: \.startIndex) { line in
                        lineText(for: line)
                            .font(.system(size: 27, design: .monospaced))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Typing exercise")
            }
            .frame(height: 150)
        }
        .frame(maxWidth: 850, alignment: .leading)
    }

    private static let typingCharWidth: CGFloat = {
        let font = NSFont.monospacedSystemFont(ofSize: 27, weight: .regular)
        return ("M" as NSString).size(withAttributes: [.font: font]).width
    }()

    private static func maxTypingCharsPerLine(width: CGFloat) -> Int {
        guard width > 0, typingCharWidth > 0 else { return 48 }
        return max(20, Int(floor(width / typingCharWidth)) - 2)
    }

    private func lineText(for line: TypingLine) -> Text {
        let all = engine.promptCharacters
        let position = engine.typingCharacters.count
        var output = AttributedString()
        let safeStart = max(0, min(line.startIndex, all.count))
        let safeDisplayEnd = max(safeStart, min(line.displayEndIndex, all.count))

        for index in safeStart..<safeDisplayEnd {
            let character = all[index]
            var letter = AttributedString(String(character))
            if index < position {
                let correct = engine.typingCharacters[index] == character
                letter.foregroundColor = correct ? BrandTheme.ink : BrandTheme.error
            } else if index == position {
                letter.foregroundColor = BrandTheme.blue
                letter.backgroundColor = BrandTheme.paleBlue
            } else {
                letter.foregroundColor = BrandTheme.muted
            }
            output.append(letter)
        }

        // Trailing wrap space indicator when caret sits at the end of a wrapped line.
        if line.endIndex > line.displayEndIndex && position == line.displayEndIndex {
            var wrapSpace = AttributedString(" ")
            wrapSpace.foregroundColor = BrandTheme.blue
            wrapSpace.backgroundColor = BrandTheme.paleBlue
            output.append(wrapSpace)
        }
        return Text(output)
    }

    private func typingResultContent(slot: Int, metrics: TypingMetrics) -> some View {
        VStack(spacing: 28) {
            Text(engine.mode.isWarmup ? "Typing round \(slot + 1) finished" : "Typing round finished")
                .font(.system(size: 24, weight: .semibold))
            HStack(spacing: 48) {
                VStack(spacing: 6) {
                    Text("\(metrics.wordsPerMinute)")
                        .font(.system(size: 64, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(BrandTheme.blue)
                    Text("WPM")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundColor(BrandTheme.muted)
                }
                VStack(spacing: 6) {
                    Text("\(metrics.accuracy)%")
                        .font(.system(size: 64, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(BrandTheme.ink)
                    Text("ACCURACY")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundColor(BrandTheme.muted)
                }
            }
            if engine.mode.isWarmup {
                Button("Continue") { engine.continueAfterTypingResult() }
                    .buttonStyle(PrimaryActionButtonStyle())
                    .keyboardShortcut(.defaultAction)
                Text("Press Return to continue — next timer waits for your first keystroke")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            } else {
                HStack(spacing: 12) {
                    if let onPlayAgain {
                        Button("Play again") { onPlayAgain() }
                            .buttonStyle(PrimaryActionButtonStyle())
                    }
                    Button("Back to Hub") { engine.backToHub() }
                        .buttonStyle(SecondaryActionButtonStyle())
                    Button("Close") { engine.closeApp() }
                        .buttonStyle(SecondaryActionButtonStyle())
                }
            }
        }
    }

    private var mathContent: some View {
        VStack(spacing: 28) {
            HStack(spacing: 20) {
                Text(engine.problem.expression + " =")
                    .font(.system(size: 64, weight: .medium))
                    .monospacedDigit()
                mathAnswerField
            }
            if engine.running {
                Text("← → move caret · Backspace/Delete edit · auto-advances when correct")
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            } else {
                Button("Start math") { engine.startMathIfReady() }
                    .buttonStyle(PrimaryActionButtonStyle())
                Text("Or press Return to begin")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            }
        }
    }

    private var mathAnswerField: some View {
        let chars = Array(engine.answer)
        let cursor = min(max(0, engine.mathCursor), chars.count)
        let prefix = String(chars[0..<cursor])
        let suffix = String(chars[cursor..<chars.count])
        return HStack(spacing: 0) {
            if !prefix.isEmpty {
                Text(prefix)
                    .font(.system(size: 55, weight: .medium))
                    .monospacedDigit()
            }
            if engine.running {
                Rectangle()
                    .fill(BrandTheme.blue)
                    .frame(width: chars.isEmpty ? 28 : 22, height: 4)
                    .offset(y: 26)
                    .padding(.horizontal, chars.isEmpty ? 0 : 2)
                    .accessibilityLabel("Math cursor")
            } else if chars.isEmpty {
                Text(" ")
                    .font(.system(size: 55, weight: .medium))
            }
            if !suffix.isEmpty {
                Text(suffix)
                    .font(.system(size: 55, weight: .medium))
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 14)
        .frame(minWidth: 150, minHeight: 94)
        .background(Color.white)
        .overlay(
            RoundedRectangle(cornerRadius: 5)
                .stroke(BrandTheme.paleBlue, lineWidth: 1)
        )
        .overlay(alignment: .bottom) {
            Rectangle().fill(BrandTheme.blue).frame(height: 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Math answer")
        .accessibilityValue(engine.answer.isEmpty ? "empty" : "\(engine.answer), cursor at \(cursor)")
    }

    private func mathResultContent(summary: MathRoundSummary, lastProblem: ArithmeticProblem, lastInput: String) -> some View {
        VStack(spacing: 26) {
            Text("Mental math finished")
                .font(.system(size: 24, weight: .semibold))
            HStack(spacing: 48) {
                VStack(spacing: 6) {
                    Text("\(summary.score)")
                        .font(.system(size: 64, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(BrandTheme.blue)
                    Text("CORRECT")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundColor(BrandTheme.muted)
                }
                VStack(spacing: 6) {
                    Text(summary.averageResponseTimeMs.map { String(format: "%.1fs", Double($0) / 1000.0) } ?? "—")
                        .font(.system(size: 64, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(BrandTheme.ink)
                    Text("AVG TIME")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundColor(BrandTheme.muted)
                }
            }

            VStack(spacing: 8) {
                Text("LAST PROBLEM WHEN TIME RAN OUT")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
                HStack(spacing: 12) {
                    Text("\(lastProblem.expression) =")
                        .foregroundColor(BrandTheme.ink)
                    Text("\(lastProblem.answer)")
                        .fontWeight(.semibold)
                        .foregroundColor(BrandTheme.blue)
                }
                .font(.system(size: 32, weight: .medium, design: .monospaced))
                .monospacedDigit()
                Text(lastInput.isEmpty ? "No answer typed" : "You had typed: \(lastInput)")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
            .background(BrandTheme.surface)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(BrandTheme.border, lineWidth: 1)
            )
            .cornerRadius(8)

            if engine.mode.isWarmup {
                Button("Continue") { engine.continueAfterMathResult() }
                    .buttonStyle(PrimaryActionButtonStyle())
                    .keyboardShortcut(.defaultAction)
                Text("Press Return to continue to Trivia")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            } else {
                HStack(spacing: 12) {
                    if let onPlayAgain {
                        Button("Play again") { onPlayAgain() }
                            .buttonStyle(PrimaryActionButtonStyle())
                    }
                    Button("Back to Hub") { engine.backToHub() }
                        .buttonStyle(SecondaryActionButtonStyle())
                    Button("Close") { engine.closeApp() }
                        .buttonStyle(SecondaryActionButtonStyle())
                }
            }
        }
    }

    private var triviaReadyContent: some View {
        VStack(spacing: 22) {
            Text("Tiered Rarity Trivia")
                .font(.system(size: 30, weight: .semibold))
            Text("\(engine.triviaPrompts.count) prompts · \(engine.durations.triviaPerPrompt)s each · 6 tiers (10–100 pts, max \(engine.triviaPrompts.count * 100))")
                .font(.system(size: 14, design: .monospaced))
                .foregroundColor(BrandTheme.muted)
            Text("Wrong guesses keep the clock running — timing out is the only 0.")
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(BrandTheme.muted)
            Button("Start trivia") { engine.startTrivia() }
                .buttonStyle(PrimaryActionButtonStyle())
                .keyboardShortcut(.defaultAction)
            Text("Or press Return to start")
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(BrandTheme.muted)
        }
    }

    @ViewBuilder
    private var triviaActiveContent: some View {
        if let prompt = engine.currentTriviaPrompt {
            VStack(spacing: 24) {
                Text(prompt.category.uppercased())
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(BrandTheme.blue)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(BrandTheme.paleBlue.opacity(0.45))
                    .cornerRadius(4)

                Text(prompt.prompt)
                    .font(.system(size: 28, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 700)

                VStack(spacing: 10) {
                    let isPendingCorrection = engine.triviaPendingCorrection != nil
                    let accent = isPendingCorrection ? BrandTheme.blue : BrandTheme.amber
                    let softAccent = isPendingCorrection ? BrandTheme.paleBlue.opacity(0.45) : BrandTheme.amberSoft
                    if let message = engine.triviaInlineMessage {
                        Text(message)
                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                            .foregroundColor(accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(softAccent)
                            .cornerRadius(6)
                    }
                    HStack(spacing: 12) {
                        TextField("Type your answer…", text: $engine.triviaInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 20, design: .monospaced))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .frame(maxWidth: 420)
                            .background(Color.white)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(engine.triviaInlineMessage == nil ? BrandTheme.paleBlue : accent, lineWidth: 1.5)
                            )
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(engine.triviaInlineMessage == nil ? BrandTheme.blue : accent).frame(height: 2)
                            }
                            .focused($triviaFieldFocused)
                            .onSubmit {
                                engine.submitTriviaAnswer()
                            }

                        Button(isPendingCorrection ? "Confirm" : "Submit") { engine.submitTriviaAnswer() }
                            .buttonStyle(PrimaryActionButtonStyle())
                    }
                }
                Text("Keep guessing until accepted · timeout is the only 0 · 6 tiers (10–100)")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            }
        }
    }

    private func triviaFeedbackContent(item: TriviaRoundResultItem, nextIndex: Int?) -> some View {
        VStack(spacing: 16) {
            if let canonical = item.matchedCanonical, let tier = item.resolvedTier {
                tierBadge(tier)
                HStack(spacing: 10) {
                    Text(canonical)
                        .font(.system(size: 32, weight: .semibold))
                    if item.matchedViaTypo == true {
                        Text("typo corrected")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(BrandTheme.muted)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(BrandTheme.surface)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(BrandTheme.border, lineWidth: 1))
                            .cornerRadius(4)
                    }
                }
                Text("+\(tier.points) pts")
                    .font(.system(size: 19, weight: .semibold, design: .monospaced))
                    .foregroundColor(BrandTheme.tierColor(for: tier))
                Text(tier.flavor)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            } else {
                Text("TIME UP")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(BrandTheme.error)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(BrandTheme.errorSoft)
                    .cornerRadius(4)
                Text(item.submitted.isEmpty ? "No accepted answer in time" : "Last guess: “\(item.submitted)”")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundColor(BrandTheme.ink)
                Text("+0 pts")
                    .font(.system(size: 16, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            }

            let choices = item.allAnswers ?? TriviaBank.all.first { $0.id == item.promptId }?.rankedChoices ?? []
            if !choices.isEmpty {
                triviaRankedListView(choices: choices, matchedCanonical: item.matchedCanonical, maxHeight: 230)
                    .frame(maxWidth: 620)
            }

            Button(nextIndex == nil ? "See results" : "Next prompt") {
                engine.continueAfterTriviaFeedback()
            }
            .buttonStyle(PrimaryActionButtonStyle())
            .keyboardShortcut(.defaultAction)
        }
    }

    private func tierBadge(_ tier: TriviaTier) -> some View {
        Text(tier.label.uppercased())
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundColor(BrandTheme.tierColor(for: tier))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(BrandTheme.tierSoftColor(for: tier))
            .cornerRadius(4)
    }

    private func triviaRankedListView(choices: [TriviaRankedChoice], matchedCanonical: String?, maxHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("ALL ACCEPTED ANSWERS (\(choices.count)) · RANKED BY TIER")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
                Spacer()
                Text("100 → 10")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            }
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(choices) { choice in
                        let isMine = choice.canonical == matchedCanonical
                        HStack(spacing: 10) {
                            Text("+\(choice.points)")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundColor(BrandTheme.tierColor(for: choice.tier))
                                .frame(width: 42, alignment: .center)
                                .padding(.vertical, 2)
                                .background(BrandTheme.tierSoftColor(for: choice.tier))
                                .cornerRadius(4)
                            Text(choice.canonical)
                                .font(.system(size: 13, weight: isMine ? .semibold : .regular, design: .monospaced))
                                .foregroundColor(BrandTheme.ink)
                            if isMine {
                                Text("YOU")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(BrandTheme.blue)
                                    .cornerRadius(4)
                            }
                            Spacer()
                            Text(choice.tier.label)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(BrandTheme.tierColor(for: choice.tier))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(isMine ? BrandTheme.paleBlue.opacity(0.35) : Color.clear)
                        .cornerRadius(4)
                    }
                }
            }
            .frame(maxHeight: maxHeight)
        }
        .padding(12)
        .background(BrandTheme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(BrandTheme.border, lineWidth: 1)
        )
        .cornerRadius(8)
    }

    private var summaryContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(engine.mode.isWarmup ? "Warm-up complete" : "Round complete")
                    .font(.system(size: 32, weight: .semibold))

                VStack(spacing: 12) {
                    ForEach(Array(engine.typingResults.enumerated()), id: \.offset) { index, result in
                        summaryRow(
                            label: engine.mode.isWarmup ? "Typing \(index + 1)" : "Typing",
                            primary: "\(result.wordsPerMinute) WPM",
                            secondary: "\(result.accuracy)% accuracy"
                        )
                    }
                    if let math = engine.lastMathSummary {
                        summaryRow(
                            label: "Mental math",
                            primary: "\(math.score) correct",
                            secondary: math.averageResponseTimeMs.map { String(format: "%.1fs avg", Double($0) / 1000.0) } ?? ""
                        )
                    }
                    if let trivia = engine.lastTriviaSummary {
                        summaryRow(
                            label: "Trivia",
                            primary: "\(trivia.totalScore) / \(trivia.maxPossibleScore) pts",
                            secondary: "\(trivia.acceptedCount)/\(trivia.items.count) matched"
                        )
                    }
                }

                if let trivia = engine.lastTriviaSummary, !trivia.items.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("TRIVIA BREAKDOWN · CLICK A ROW TO SEE EVERY ANSWER")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(BrandTheme.muted)
                        ForEach(trivia.items) { item in
                            let expanded = engine.expandedTriviaPromptId == item.promptId
                            VStack(alignment: .leading, spacing: 8) {
                                Button {
                                    engine.expandedTriviaPromptId = expanded ? nil : item.promptId
                                } label: {
                                    HStack(spacing: 12) {
                                        if let tier = item.resolvedTier {
                                            Text(tier.label)
                                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                                .foregroundColor(BrandTheme.tierColor(for: tier))
                                                .frame(width: 74)
                                                .padding(.vertical, 2)
                                                .background(BrandTheme.tierSoftColor(for: tier))
                                                .cornerRadius(4)
                                        } else {
                                            Text("Time up")
                                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                                .foregroundColor(BrandTheme.error)
                                                .frame(width: 74)
                                                .padding(.vertical, 2)
                                                .background(BrandTheme.errorSoft)
                                                .cornerRadius(4)
                                        }
                                        Text(item.matchedCanonical ?? "Timed out")
                                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                                            .foregroundColor(item.matchedCanonical == nil ? BrandTheme.muted : BrandTheme.ink)
                                            .lineLimit(1)
                                            .frame(width: 150, alignment: .leading)
                                        Text(item.prompt)
                                            .font(.system(size: 12))
                                            .foregroundColor(BrandTheme.muted)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("+\(item.rarity)")
                                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                            .foregroundColor(item.resolvedTier.map { BrandTheme.tierColor(for: $0) } ?? BrandTheme.muted)
                                        Text(expanded ? "−" : "+")
                                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                                            .foregroundColor(BrandTheme.muted)
                                            .frame(width: 16)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if expanded {
                                    let choices = item.allAnswers ?? TriviaBank.all.first { $0.id == item.promptId }?.rankedChoices ?? []
                                    if !choices.isEmpty {
                                        triviaRankedListView(choices: choices, matchedCanonical: item.matchedCanonical, maxHeight: 190)
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(BrandTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(BrandTheme.border, lineWidth: 1)
                    )
                    .cornerRadius(8)
                }

                HStack(spacing: 12) {
                    Button("Back to Hub") { engine.backToHub() }
                        .buttonStyle(PrimaryActionButtonStyle())
                    if !engine.mode.isWarmup, let onPlayAgain {
                        Button("Play again") { onPlayAgain() }
                            .buttonStyle(SecondaryActionButtonStyle())
                    }
                    Button("Close") { engine.closeApp() }
                        .buttonStyle(SecondaryActionButtonStyle())
                }
                .padding(.top, 6)
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(.vertical, 8)
        }
    }

    private func summaryRow(label: String, primary: String, secondary: String) -> some View {
        HStack {
            Text(label)
                .foregroundColor(BrandTheme.ink)
            Spacer()
            Text(primary)
                .fontWeight(.semibold)
                .foregroundColor(BrandTheme.blue)
            if !secondary.isEmpty {
                Text(secondary)
                    .foregroundColor(BrandTheme.muted)
            }
        }
        .font(.system(size: 16, design: .monospaced))
        .padding(.vertical, 8)
        .padding(.horizontal, 14)
        .background(BrandTheme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(BrandTheme.border, lineWidth: 1)
        )
        .cornerRadius(6)
    }

    private var isCompletedScreen: Bool {
        if case .summary = engine.phase { return true }
        if !engine.mode.isWarmup, case .typingResult = engine.phase { return true }
        if !engine.mode.isWarmup, case .mathResult = engine.phase { return true }
        return false
    }

    private var footer: some View {
        HStack {
            if isCompletedScreen {
                Text("Saved to history on this Mac")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            } else {
                Text(engine.mode.isWarmup ? "Every finished round is saved automatically" : "Individual play")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            }
            Spacer()
            if !isCompletedScreen {
                Button(engine.mode.isWarmup ? "Skip this time" : "Back to Hub") {
                    engine.showingSkip = true
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(BrandTheme.muted)
            }
        }
    }

    private func timeString(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
