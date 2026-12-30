import AppKit
import SwiftUI

private struct TypingResult {
    let wordsPerMinute: Int
    let accuracy: Int
}

private struct ArithmeticProblem {
    let expression: String
    let answer: Int

    static func make() -> ArithmeticProblem {
        switch Int.random(in: 0...3) {
        case 0:
            let first = Int.random(in: 2...100)
            let second = Int.random(in: 2...100)
            return ArithmeticProblem(expression: "\(first) + \(second)", answer: first + second)
        case 1:
            let first = Int.random(in: 2...100)
            let second = Int.random(in: 2...100)
            return ArithmeticProblem(expression: "\(first + second) − \(first)", answer: second)
        case 2:
            let first = Int.random(in: 2...12)
            let second = Int.random(in: 2...100)
            return ArithmeticProblem(expression: "\(first) × \(second)", answer: first * second)
        default:
            let first = Int.random(in: 2...12)
            let second = Int.random(in: 2...100)
            return ArithmeticProblem(expression: "\(first * second) ÷ \(first)", answer: second)
        }
    }
}

@MainActor
private final class WarmupModel: ObservableObject {
    enum Phase {
        case typing(Int)
        case math
        case summary
    }

    @Published var phase: Phase = .typing(0)
    @Published var typingCharacters: [Character] = []
    @Published var remaining = 15
    @Published var problem = ArithmeticProblem.make()
    @Published var answer = ""
    @Published var mathScore = 0
    @Published var results: [TypingResult] = []
    @Published var showingSkip = false
    @Published var running = false
    @Published var words = WarmupModel.makeWords()

    private var deadline: Date?
    private var timer: Timer?
    private var attempts = 0
    private var correctAttempts = 0
    private var done = false
    private let onClose: () -> Void

    init(onClose: @escaping () -> Void) {
        self.onClose = onClose
    }

    private static let vocabulary = """
    river light near window field paper quiet morning land soft after mountain wide switch     open bridge glass coast another still across map north wind space bright early trail     reach garden point ocean often every line clear sun green build place water time     turn found mile story learn day spring walk cloud stone simple road small sound     move rest deep world bring view change shape tree listen think once light again     west under leaf far close clear blue keep path sound sky snow shore find watch
    """.split(separator: " ").map(String.init)

    private static func makeWords() -> [String] {
        (0..<180).map { _ in vocabulary.randomElement()! }
    }

    var prompt: [Character] {
        Array(words.joined(separator: " "))
    }

    func keyDown(_ event: NSEvent) {
        guard !showingSkip, !done else { return }
        if let deadline, Date() >= deadline {
            finishRound()
            return
        }
        switch phase {
        case .typing:
            handleTyping(event)
        case .math:
            handleMath(event)
        case .summary:
            break
        }
    }

    private func handleTyping(_ event: NSEvent) {
        if event.keyCode == 51 {
            if !typingCharacters.isEmpty {
                typingCharacters.removeLast()
            }
            return
        }
        guard let value = event.characters, value.count == 1,
              let character = value.first,
              character == " " || character.isLetter,
              typingCharacters.count < prompt.count else { return }
        if !running {
            start(seconds: 15)
        }
        let index = typingCharacters.count
        attempts += 1
        if character == prompt[index] {
            correctAttempts += 1
        }
        typingCharacters.append(character)
    }

    private func handleMath(_ event: NSEvent) {
        if !running {
            if event.keyCode == 36 || event.keyCode == 76 {
                start(seconds: 120)
            }
            return
        }
        if event.keyCode == 51 {
            if !answer.isEmpty {
                answer.removeLast()
            }
            return
        }
        guard let value = event.characters, value.count == 1,
              let character = value.first, character.isASCII, character.isNumber,
              answer.count < 6 else { return }
        answer.append(character)
        if Int(answer) == problem.answer {
            mathScore += 1
            answer = ""
            problem = ArithmeticProblem.make()
        }
    }

    private func start(seconds: Int) {
        running = true
        deadline = Date().addingTimeInterval(TimeInterval(seconds))
        remaining = seconds
        timer?.invalidate()
        let newTimer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        timer = newTimer
        RunLoop.main.add(newTimer, forMode: .common)
    }

    private func tick() {
        guard let deadline else { return }
        let seconds = deadline.timeIntervalSinceNow
        if seconds <= 0 {
            finishRound()
        } else {
            remaining = Int(ceil(seconds))
        }
    }

    private func finishRound() {
        timer?.invalidate()
        timer = nil
        deadline = nil
        running = false
        switch phase {
        case .typing(let index):
            let correctlyTyped = zip(typingCharacters, prompt).filter { $0 == $1 }.count
            let wpm = Int((Double(correctlyTyped) / 5 / 0.25).rounded())
            let accuracy = attempts == 0 ? 0 : Int((100 * Double(correctAttempts) / Double(attempts)).rounded())
            results.append(TypingResult(wordsPerMinute: wpm, accuracy: accuracy))
            if index == 0 {
                typingCharacters = []
                words = Self.makeWords()
                attempts = 0
                correctAttempts = 0
                remaining = 15
                phase = .typing(1)
            } else {
                remaining = 120
                phase = .math
            }
        case .math:
            remaining = 0
            phase = .summary
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                self?.complete()
            }
        case .summary:
            break
        }
    }

    func complete() {
        guard !done else { return }
        done = true
        timer?.invalidate()
        timer = nil
        onClose()
    }
}

private struct KeyboardCapture: NSViewRepresentable {
    let model: WarmupModel

    func makeNSView(context: Context) -> KeyView {
        let view = KeyView()
        view.onKeyDown = { [weak model] event in model?.keyDown(event) }
        DispatchQueue.main.async { [weak view] in
            guard let view else { return }
            view.window?.makeFirstResponder(view)
        }
        return view
    }

    func updateNSView(_ view: KeyView, context: Context) {
        view.onKeyDown = { [weak model] event in model?.keyDown(event) }
        if context.coordinator.wasShowingSkip && !model.showingSkip {
            DispatchQueue.main.async { [weak view] in
                guard let view else { return }
                view.window?.makeFirstResponder(view)
            }
        }
        context.coordinator.wasShowingSkip = model.showingSkip
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var wasShowingSkip = false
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
    @StateObject private var model: WarmupModel

    init(onClose: @escaping () -> Void) {
        _model = StateObject(wrappedValue: WarmupModel(onClose: onClose))
    }

    private let ink = Color(red: 23 / 255, green: 23 / 255, blue: 23 / 255)
    private let muted = Color(red: 107 / 255, green: 107 / 255, blue: 107 / 255)
    private let blue = Color(red: 65 / 255, green: 131 / 255, blue: 196 / 255)
    private let paleBlue = Color(red: 200 / 255, green: 222 / 255, blue: 241 / 255)

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()
            KeyboardCapture(model: model).frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: 0) {
                header
                Spacer(minLength: 30)
                content
                Spacer(minLength: 30)
                footer
            }
            .padding(.horizontal, 48)
            .padding(.vertical, 34)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundColor(ink)
        .alert("Skip this time?", isPresented: $model.showingSkip) {
            Button("Keep going", role: .cancel) {}
                .keyboardShortcut(.defaultAction)
            Button("Skip this time", role: .destructive) { model.complete() }
        } message: {
            Text("You can open the warm-up again whenever you like.")
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 3) {
                ForEach(0..<3) { index in
                    Rectangle().fill(progressColor(index))
                        .frame(width: 9, height: 9)
                }
            }
            .frame(maxWidth: .infinity)
            HStack(spacing: 16) {
                if case .math = model.phase {
                    Text("\(model.mathScore) correct").foregroundColor(muted)
                }
                if case .summary = model.phase {
                    EmptyView()
                } else {
                    Text(timeString(model.remaining)).foregroundColor(blue)
                        .monospacedDigit()
                }
            }
            .font(.system(size: 13, design: .monospaced))
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        switch model.phase {
        case .typing(let index): return "TYPING · \(index + 1) OF 2"
        case .math: return "MENTAL MATH"
        case .summary: return "COMPLETE"
        }
    }

    private var progress: Int {
        switch model.phase {
        case .typing(let index): return index
        case .math: return 2
        case .summary: return 3
        }
    }

    private func progressColor(_ index: Int) -> Color {
        if index < progress { return paleBlue }
        if index == progress { return blue }
        return Color(red: 238 / 255, green: 238 / 255, blue: 238 / 255)
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .typing:
            typingContent
        case .math:
            mathContent
        case .summary:
            summaryContent
        }
    }

    private var typingContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(model.running ? " " : "Start typing when you’re ready")
                .font(.system(size: 13, design: .monospaced))
                .foregroundColor(muted)
            promptText
                .font(.system(size: 27, design: .monospaced))
                .lineSpacing(12)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Typing exercise")
        }
        .frame(maxWidth: 850, alignment: .leading)
    }

    private var promptText: Text {
        let all = model.prompt
        let position = model.typingCharacters.count
        // Keep the current word on screen for fast typists.
        let start: Int = {
            guard position > 100 else { return 0 }
            var index = max(0, position - 50)
            while index > 0 && all[index - 1] != " " { index -= 1 }
            return index
        }()
        var end = min(all.count, start + 250)
        while end < all.count && all[end] != " " { end += 1 }
        var output = AttributedString()
        guard start < end else { return Text(output) }
        for index in start..<end {
            let character = all[index]
            var letter = AttributedString(String(character))
            if index < position {
                let correct = model.typingCharacters[index] == character
                letter.foregroundColor = correct ? ink : .red
            } else if index == position {
                letter.foregroundColor = blue
                letter.backgroundColor = paleBlue
            } else {
                letter.foregroundColor = muted
            }
            output.append(letter)
        }
        return Text(output)
    }

    private var mathContent: some View {
        VStack(spacing: 28) {
            HStack(spacing: 20) {
                Text(model.problem.expression + " =")
                    .font(.system(size: 64, weight: .medium))
                    .monospacedDigit()
                Text(model.answer.isEmpty ? " " : model.answer)
                    .font(.system(size: 55, weight: .medium))
                    .monospacedDigit()
                    .frame(minWidth: 130, minHeight: 94)
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(paleBlue, lineWidth: 1)
                    )
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(blue).frame(height: 2)
                    }
            }
            Text(model.running ? " " : "Press Return to begin")
                .font(.system(size: 13, design: .monospaced))
                .foregroundColor(muted)
        }
        .accessibilityElement(children: .combine)
    }

    private var summaryContent: some View {
        VStack(alignment: .leading, spacing: 25) {
            Text("Warm-up complete")
                .font(.system(size: 34, weight: .semibold))
            ForEach(Array(model.results.enumerated()), id: \.offset) { index, result in
                HStack {
                    Text("Typing \(index + 1)")
                    Spacer()
                    Text("\(result.wordsPerMinute) WPM")
                    Text("\(result.accuracy)% accuracy").foregroundColor(muted)
                }
            }
            HStack {
                Text("Mental math")
                Spacer()
                Text("\(model.mathScore) correct")
            }
        }
        .font(.system(size: 17, design: .monospaced))
        .frame(maxWidth: 550)
    }

    private var footer: some View {
        HStack {
            Spacer()
            if case .summary = model.phase {
                Text("Closing shortly").foregroundColor(muted)
                    .font(.system(size: 12, design: .monospaced))
            } else {
                Button("Skip this time") { model.showingSkip = true }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(muted)
            }
        }
    }

    private func timeString(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
