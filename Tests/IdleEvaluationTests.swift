import Foundation

@main
enum IdleEvaluationTests {
    static func main() {
        let eightHours: TimeInterval = 28_800
        func check(_ previous: TimeInterval, _ current: TimeInterval,
                   _ elapsed: TimeInterval, _ expected: Bool) {
            precondition(
                IdleEvaluation.reachedThreshold(
                    previousIdle: previous,
                    currentIdle: current,
                    elapsed: elapsed,
                    threshold: eightHours
                ) == expected,
                "Unexpected result for previous=\(previous), current=\(current), elapsed=\(elapsed)"
            )
        }
        check(0, 28_800, 1, true)              // Monitor starts after a long idle.
        check(28_799.5, 0.4, 1, true)          // Input occurred just after the threshold.
        check(28_799.5, 0.8, 1, false)         // Input occurred before the threshold.
        check(28_799, 28_799.8, 1, false)      // Approaching threshold without input.
        check(50, 0.5, 29_000, true)           // Sleep followed by input.
        check(0.1, 0.5, 28_801, true)          // Wake input exceeds the pre-sleep idle sample.
        check(0.1, 1.1, 1, false)              // Idle counter progressed without input.
        check(20, 0.5, 2, false)               // Ordinary short break.
        precondition(!IdleEvaluation.observedInput(previousIdle: 0.1, currentIdle: 0.1, previousCounts: [1, 2], currentCounts: [1, 2]))
        precondition(!IdleEvaluation.observedInput(previousIdle: 0.1, currentIdle: 0.5, previousCounts: [1, 2], currentCounts: [1, 2]))
        precondition(IdleEvaluation.observedInput(previousIdle: 0.1, currentIdle: 0.5, previousCounts: [1, 2], currentCounts: [2, 2]))
        precondition(IdleEvaluation.observedInput(previousIdle: 0.5, currentIdle: 0.1, previousCounts: [1, 2], currentCounts: [1, 2]))
        precondition(IdleEvaluation.observedInput(previousIdle: 28_799.5, currentIdle: 0.4, previousCounts: [1, 2], currentCounts: [2, 2]))
        precondition(!IdleEvaluation.observedInput(previousIdle: 3, currentIdle: 3.1, previousCounts: [1], currentCounts: [2]))
        print("Idle threshold tests passed")
    }
}
