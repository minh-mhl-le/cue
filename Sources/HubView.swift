import SwiftUI

enum HubTab: String, CaseIterable {
    case warmup = "Warm-up"
    case play = "Play"
    case history = "History"
}

@MainActor
final class AppController: ObservableObject {
    @Published var tab: HubTab = .warmup
    @Published var activeEngine: SessionEngine?
    @Published var historyRange: HistoryRange = .month
    @Published var historyOriginFilter: HistoryOriginFilter = .all

    let store: HistoryStore
    private let onCloseApp: () -> Void

    init(
        store: HistoryStore = HistoryStore(),
        initialLaunchMode: LaunchMode,
        onCloseApp: @escaping () -> Void
    ) {
        self.store = store
        self.onCloseApp = onCloseApp
        if initialLaunchMode == .idleTrigger {
            startWarmup(launchMode: .idleTrigger)
        }
    }

    func startWarmup(launchMode: LaunchMode = .manual) {
        activeEngine = SessionEngine(
            mode: .warmup(launchMode: launchMode),
            store: store,
            onReturnToHub: { [weak self] in
                self?.activeEngine = nil
                self?.tab = .warmup
            },
            onCloseApp: onCloseApp
        )
    }

    func startIndividual(_ kind: RoundKind) {
        activeEngine = SessionEngine(
            mode: .individual(kind),
            store: store,
            onReturnToHub: { [weak self] in
                self?.activeEngine = nil
                self?.tab = .play
            },
            onCloseApp: onCloseApp
        )
    }

    func triggerIdleWarmupIfNeeded() {
        if let active = activeEngine, active.mode == .warmup(launchMode: .idleTrigger), active.phase != .summary {
            return
        }
        activeEngine?.stopForReplacement()
        startWarmup(launchMode: .idleTrigger)
    }
}

struct HubView: View {
    @ObservedObject var controller: AppController
    @ObservedObject private var store: HistoryStore

    init(controller: AppController) {
        self.controller = controller
        self._store = ObservedObject(wrappedValue: controller.store)
    }

    var body: some View {
        Group {
            if let engine = controller.activeEngine {
                WarmupView(
                    engine: engine,
                    onPlayAgain: engine.mode.isWarmup ? nil : {
                        if case .individual(let kind) = engine.mode {
                            controller.startIndividual(kind)
                        }
                    }
                )
                .id(engine.sessionId)
            } else {
                hubShell
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
        .foregroundColor(BrandTheme.ink)
    }

    private var hubShell: some View {
        VStack(spacing: 0) {
            hubHeader
            Divider().foregroundColor(BrandTheme.border)
            Group {
                switch controller.tab {
                case .warmup:
                    warmupTab
                case .play:
                    playTab
                case .history:
                    HistoryView(store: store, range: $controller.historyRange, originFilter: $controller.historyOriginFilter)
                }
            }
            .padding(.horizontal, 40)
            .padding(.top, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private var hubHeader: some View {
        HStack {
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    Rectangle().fill(BrandTheme.paleBlue).frame(width: 7, height: 7)
                    Rectangle().fill(BrandTheme.blue).frame(width: 7, height: 7)
                }
                Text("BRAIN WARMUP")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(HubTab.allCases, id: \.self) { item in
                    Button(item.rawValue) {
                        controller.tab = item
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: controller.tab == item ? .semibold : .regular, design: .monospaced))
                    .foregroundColor(controller.tab == item ? BrandTheme.blue : BrandTheme.muted)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(controller.tab == item ? BrandTheme.paleBlue.opacity(0.35) : Color.clear)
                    )
                }
            }
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 18)
    }

    private var warmupTab: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Guided Warm-up")
                    .font(.system(size: 34, weight: .semibold))
                Text("Two 15-second typing rounds, 120 seconds of mental math, and seven original trivia prompts.")
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            }

            HStack(spacing: 10) {
                roundPill(index: 1, title: "Typing 1", meta: "15s · live WPM")
                roundPill(index: 2, title: "Typing 2", meta: "15s · live WPM")
                roundPill(index: 3, title: "Mental math", meta: "120s · auto-advance")
                roundPill(index: 4, title: "Trivia", meta: "7 × 25s · rarity")
            }

            HStack(spacing: 16) {
                Button("Start Warm-up") {
                    controller.startWarmup(launchMode: .manual)
                }
                .buttonStyle(PrimaryActionButtonStyle())

                Button("View History") {
                    controller.tab = .history
                }
                .buttonStyle(SecondaryActionButtonStyle())
            }

            Divider()

            activityStrip
            Spacer()
        }
        .frame(maxWidth: 820, alignment: .leading)
    }

    private func roundPill(index: Int, title: String, meta: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Rectangle().fill(BrandTheme.blue).frame(width: 7, height: 7)
                Text("0\(index)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            }
            Text(title)
                .font(.system(size: 14, weight: .semibold))
            Text(meta)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(BrandTheme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(BrandTheme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(BrandTheme.border, lineWidth: 1)
        )
        .cornerRadius(8)
    }

    private var activityStrip: some View {
        let days = lastDays(14)
        let warmupCount = store.data.completedWarmups.count
        let roundCount = store.data.rounds.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("RECENT 14 DAYS")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
                Spacer()
                Text("\(warmupCount) full warm-ups · \(roundCount) saved rounds")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            }
            HStack(spacing: 6) {
                ForEach(days, id: \.self) { day in
                    let count = store.data.completedWarmups.filter {
                        Calendar.current.isDate($0.completedAt, inSameDayAs: day)
                    }.count
                    let roundAny = store.data.rounds.contains {
                        Calendar.current.isDate($0.timestamp, inSameDayAs: day)
                    }
                    RoundedRectangle(cornerRadius: 3)
                        .fill(dayColor(fullWarmups: count, hasRounds: roundAny))
                        .frame(width: 24, height: 24)
                }
            }
        }
    }

    private func dayColor(fullWarmups: Int, hasRounds: Bool) -> Color {
        if fullWarmups >= 2 { return BrandTheme.blue }
        if fullWarmups == 1 { return BrandTheme.blue.opacity(0.65) }
        if hasRounds { return BrandTheme.paleBlue }
        return BrandTheme.emptySquare
    }

    private func lastDays(_ count: Int) -> [Date] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return (0..<count).reversed().compactMap { offset in
            cal.date(byAdding: .day, value: -offset, to: today)
        }
    }

    private var playTab: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Individual Games")
                    .font(.system(size: 32, weight: .semibold))
                Text("Play any round on its own. Every finished round saves to your history.")
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            }

            HStack(spacing: 16) {
                gameCard(
                    title: "Typing",
                    detail: "15 seconds · live WPM and accuracy",
                    button: "Play Typing"
                ) { controller.startIndividual(.typing) }

                gameCard(
                    title: "Mental Math",
                    detail: "120 seconds · +, −, ×, ÷ · auto-advance",
                    button: "Play Math"
                ) { controller.startIndividual(.math) }

                gameCard(
                    title: "Trivia",
                    detail: "7 prompts · 25s each · offline rarity bank",
                    button: "Play Trivia"
                ) { controller.startIndividual(.trivia) }
            }
            Spacer()
        }
        .frame(maxWidth: 880, alignment: .leading)
    }

    private func gameCard(title: String, detail: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 20, weight: .semibold))
            Text(detail)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(BrandTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 10)
            Button(button, action: action)
                .buttonStyle(PrimaryActionButtonStyle())
        }
        .frame(maxWidth: .infinity, minHeight: 160, alignment: .leading)
        .padding(20)
        .background(BrandTheme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(BrandTheme.border, lineWidth: 1)
        )
        .cornerRadius(8)
    }
}
