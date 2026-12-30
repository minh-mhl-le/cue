import Foundation

enum IdleEvaluation {
    static func reachedThreshold(
        previousIdle: TimeInterval,
        currentIdle: TimeInterval,
        elapsed: TimeInterval,
        threshold: TimeInterval
    ) -> Bool {
        if currentIdle >= threshold { return true }
        guard elapsed > 0 else { return false }
        // Estimate the idle duration immediately before input reset the counter.
        // Compare against expected progression because a wake-up input may leave
        // the counter above its value at the last sample before sleep.
        return previousIdle + elapsed - currentIdle >= threshold
    }

    static func observedInput(previousIdle: TimeInterval, currentIdle: TimeInterval,
                              previousCounts: [UInt32]?, currentCounts: [UInt32]) -> Bool {
        guard currentIdle < 3 else { return false }
        let eventCountChanged = previousCounts.map { $0 != currentCounts } ?? false
        return eventCountChanged || currentIdle < previousIdle
    }
}
