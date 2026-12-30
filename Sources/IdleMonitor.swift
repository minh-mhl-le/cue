import AppKit
import CoreGraphics
import Foundation

// The monitor only reads aggregate time since input. It never records keystrokes.
final class IdleMonitor: NSObject {
    private let threshold: TimeInterval = 8 * 60 * 60
    private var sawLongIdle = false
    private var wasLocked = false
    private var timer: Timer?
    private var launchPending = false
    private var lastSampleTime = Date()
    private var lastSampleUptime = ProcessInfo.processInfo.systemUptime
    private var lastIdle: TimeInterval = 0
    private var lastEventCounts: [UInt32]?
    private let observedEventTypes: [CGEventType] = [
        .keyDown, .keyUp, .flagsChanged,
        .mouseMoved, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
        .otherMouseDown, .otherMouseUp, .leftMouseDragged, .rightMouseDragged,
        .otherMouseDragged, .scrollWheel, .tabletPointer, .tabletProximity
    ]

    func start() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(locked), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        center.addObserver(self, selector: #selector(unlocked), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.sample()
        }
    }

    @objc private func locked() { wasLocked = true }
    @objc private func unlocked() {
        wasLocked = false
        triggerIfEligible()
    }

    private func sample() {
        // Aggregate event counters contain no key codes, text, coordinates, or clicks.
        let eventCounts = observedEventTypes.map {
            CGEventSource.counterForEventType(.hidSystemState, eventType: $0)
        }
        let idle = CGEventSource.secondsSinceLastEventType(
            .hidSystemState,
            eventType: CGEventType(rawValue: UInt32.max)!
        )
        let now = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
        // Wall time includes sleep. Uptime also covers a backwards wall-clock adjustment.
        let elapsed = max(now.timeIntervalSince(lastSampleTime), uptime - lastSampleUptime)
        if IdleEvaluation.reachedThreshold(previousIdle: lastIdle, currentIdle: idle, elapsed: elapsed, threshold: threshold) {
            sawLongIdle = true
        }
        let observedInput = IdleEvaluation.observedInput(
            previousIdle: lastIdle, currentIdle: idle,
            previousCounts: lastEventCounts, currentCounts: eventCounts
        )
        lastSampleTime = now
        lastSampleUptime = uptime
        lastIdle = idle
        lastEventCounts = eventCounts
        if sawLongIdle && observedInput {
            triggerIfEligible()
        }
    }

    private func triggerIfEligible() {
        guard sawLongIdle, !wasLocked, !launchPending else { return }
        if let session = CGSessionCopyCurrentDictionary() as? [String: Any] {
            if let onConsole = session[kCGSessionOnConsoleKey as String] as? Bool, !onConsole {
                return
            }
            // macOS has no public initial lock-state query. This complements lock notifications
            // when the monitor starts while a session is already locked.
            if let locked = session["CGSSessionScreenIsLocked"] as? Bool, locked {
                return
            }
        }
        sawLongIdle = false
        launchPending = true
        let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.minhle.brainwarmup")
        let readyToReceiveNotification = runningApps.contains { $0.isFinishedLaunching && !$0.isTerminated }
        var sentNotification = false
        if readyToReceiveNotification {
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name(SessionRules.autoWarmupNotification),
                object: "com.minhle.brainwarmup.monitor",
                userInfo: nil,
                deliverImmediately: true
            )
            sentNotification = true
        }
        let appURL = Bundle.main.bundleURL
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        if !readyToReceiveNotification {
            configuration.arguments = [SessionRules.autoWarmupArgument]
        }
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { [weak self] _, error in
            DispatchQueue.main.async {
                self?.launchPending = false
                if let error {
                    if !sentNotification {
                        self?.sawLongIdle = true
                    }
                    NSLog("Brain Warmup could not open: %@", error.localizedDescription)
                }
            }
        }
    }
}

@main
struct MonitorMain {
    static func main() {
        let monitor = IdleMonitor()
        monitor.start()
        RunLoop.main.run()
    }
}
