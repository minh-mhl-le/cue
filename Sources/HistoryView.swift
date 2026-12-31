import Charts
import SwiftUI

struct HistoryView: View {
    @ObservedObject var store: HistoryStore
    @Binding var range: HistoryRange
    @Binding var originFilter: HistoryOriginFilter

    private var rounds: [RoundRecord] {
        store.filteredRounds(range: range, origin: originFilter)
    }

    private var typingRounds: [RoundRecord] {
        rounds.filter { $0.kind == .typing && $0.typing != nil }
    }

    private var mathRounds: [RoundRecord] {
        rounds.filter { $0.kind == .math && $0.math != nil }
    }

    private var triviaRounds: [RoundRecord] {
        rounds.filter { $0.kind == .trivia && $0.trivia != nil }
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, HH:mm"
        return formatter
    }()

    private var fullWarmupsCount: Int {
        guard originFilter != .individual else { return 0 }
        return store.filteredWarmups(range: range).count
    }

    private var averageWPM: String {
        let values = typingRounds.compactMap { $0.typing?.wordsPerMinute }
        guard !values.isEmpty else { return "—" }
        let avg = Double(values.reduce(0, +)) / Double(values.count)
        return "\(Int(avg.rounded()))"
    }

    private var bestMathScore: String {
        guard let best = mathRounds.compactMap({ $0.math?.score }).max() else { return "—" }
        return "\(best)"
    }

    private var averageTriviaScore: String {
        let values = triviaRounds.compactMap { $0.trivia?.totalScore }
        guard !values.isEmpty else { return "—" }
        let avg = Double(values.reduce(0, +)) / Double(values.count)
        return "\(Int(avg.rounded()))"
    }

    private struct OperationMetric: Identifiable {
        var id: String { operation.rawValue }
        let operation: MathOperation
        let avgMs: Double
        let count: Int
    }

    private var mathOperationMetrics: [OperationMetric] {
        MathOperation.allCases.compactMap { op in
            let matching = mathRounds
                .compactMap { $0.math?.attempts }
                .flatMap { $0 }
                .filter { $0.operation == op }
            guard !matching.isEmpty else { return nil }
            let avg = Double(matching.reduce(0) { $0 + $1.responseTimeMs }) / Double(matching.count)
            return OperationMetric(operation: op, avgMs: avg, count: matching.count)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            filtersBar
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    statStrip
                    if rounds.isEmpty {
                        emptyState
                    } else {
                        typingCharts
                        mathCharts
                        triviaCharts
                        recentRoundsList
                    }
                }
                .padding(.bottom, 28)
            }
        }
    }

    private var filtersBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(HistoryRange.allCases, id: \.self) { item in
                    filterPill(label: item.label, selected: range == item) {
                        range = item
                    }
                }
            }
            .padding(3)
            .background(BrandTheme.surface)
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(BrandTheme.border, lineWidth: 1)
            )
            .cornerRadius(7)

            Spacer()

            HStack(spacing: 4) {
                ForEach(HistoryOriginFilter.allCases, id: \.self) { item in
                    filterPill(label: item.label, selected: originFilter == item) {
                        originFilter = item
                    }
                }
            }
            .padding(3)
            .background(BrandTheme.surface)
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(BrandTheme.border, lineWidth: 1)
            )
            .cornerRadius(7)
        }
    }

    private func filterPill(label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: selected ? .semibold : .regular, design: .monospaced))
            .foregroundColor(selected ? BrandTheme.blue : BrandTheme.muted)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(selected ? BrandTheme.paleBlue.opacity(0.45) : Color.clear)
            )
    }

    private func roundCountLabel(_ count: Int) -> String {
        count == 1 ? "1 round" : "\(count) rounds"
    }

    private var statStrip: some View {
        HStack(spacing: 12) {
            statTile(title: "FULL WARM-UPS", value: "\(fullWarmupsCount)", detail: range.label)
            statTile(title: "AVG WPM", value: averageWPM, detail: roundCountLabel(typingRounds.count))
            statTile(title: "BEST MATH", value: bestMathScore, detail: roundCountLabel(mathRounds.count))
            statTile(title: "AVG TRIVIA", value: averageTriviaScore, detail: roundCountLabel(triviaRounds.count))
        }
    }

    private func statTile(title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundColor(BrandTheme.muted)
            Text(value)
                .font(.system(size: 28, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(BrandTheme.ink)
            Text(detail)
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

    private var emptyState: some View {
        VStack(spacing: 10) {
            Text("No rounds recorded in this filter yet")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(BrandTheme.ink)
            Text("Finish a warm-up or play an individual game to start building your charts.")
                .font(.system(size: 13, design: .monospaced))
                .foregroundColor(BrandTheme.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
        .background(BrandTheme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(BrandTheme.border, lineWidth: 1)
        )
        .cornerRadius(8)
    }

    private var typingCharts: some View {
        chartCard(title: "TYPING · WPM & ACCURACY") {
            if typingRounds.isEmpty {
                Text("No typing rounds in this range.")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            } else {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("WPM")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(BrandTheme.muted)
                        Chart(Array(typingRounds.enumerated()), id: \.element.id) { index, round in
                            if let metrics = round.typing {
                                LineMark(
                                    x: .value("Round", index + 1),
                                    y: .value("WPM", metrics.wordsPerMinute)
                                )
                                .foregroundStyle(BrandTheme.blue)
                                PointMark(
                                    x: .value("Round", index + 1),
                                    y: .value("WPM", metrics.wordsPerMinute)
                                )
                                .foregroundStyle(BrandTheme.blue)
                            }
                        }
                        .frame(height: 150)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Accuracy (%)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(BrandTheme.muted)
                        Chart(Array(typingRounds.enumerated()), id: \.element.id) { index, round in
                            if let metrics = round.typing {
                                LineMark(
                                    x: .value("Round", index + 1),
                                    y: .value("Accuracy", metrics.accuracy)
                                )
                                .foregroundStyle(BrandTheme.ink)
                                PointMark(
                                    x: .value("Round", index + 1),
                                    y: .value("Accuracy", metrics.accuracy)
                                )
                                .foregroundStyle(BrandTheme.ink)
                            }
                        }
                        .chartYScale(domain: 0...100)
                        .frame(height: 150)
                    }
                }
            }
        }
    }

    private var mathCharts: some View {
        chartCard(title: "MENTAL MATH · SCORE & RESPONSE TIME BY OPERATION") {
            if mathRounds.isEmpty {
                Text("No math rounds in this range.")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            } else {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Correct answers")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(BrandTheme.muted)
                        Chart(Array(mathRounds.enumerated()), id: \.element.id) { index, round in
                            if let summary = round.math {
                                BarMark(
                                    x: .value("Round", index + 1),
                                    y: .value("Score", summary.score)
                                )
                                .foregroundStyle(BrandTheme.blue)
                            }
                        }
                        .frame(height: 150)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Avg response (seconds)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(BrandTheme.muted)
                        if mathOperationMetrics.isEmpty {
                            Text("No solved problems logged yet.")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(BrandTheme.muted)
                                .frame(height: 150)
                        } else {
                            Chart(mathOperationMetrics) { metric in
                                BarMark(
                                    x: .value("Operation", metric.operation.symbol),
                                    y: .value("Seconds", metric.avgMs / 1000.0)
                                )
                                .foregroundStyle(BrandTheme.paleBlue)
                            }
                            .frame(height: 150)
                        }
                    }
                }
            }
        }
    }

    private var triviaCharts: some View {
        chartCard(title: "TRIVIA · RARITY SCORE & AVG RESPONSE TIME") {
            if triviaRounds.isEmpty {
                Text("No trivia rounds in this range.")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(BrandTheme.muted)
            } else {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Total score (out of 700)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(BrandTheme.muted)
                        Chart(Array(triviaRounds.enumerated()), id: \.element.id) { index, round in
                            if let summary = round.trivia {
                                BarMark(
                                    x: .value("Round", index + 1),
                                    y: .value("Score", summary.totalScore)
                                )
                                .foregroundStyle(BrandTheme.blue)
                            }
                        }
                        .chartYScale(domain: 0...700)
                        .frame(height: 150)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Avg prompt time (seconds)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(BrandTheme.muted)
                        Chart(Array(triviaRounds.enumerated()), id: \.element.id) { index, round in
                            if let avgMs = round.trivia?.averageResponseTimeMs {
                                LineMark(
                                    x: .value("Round", index + 1),
                                    y: .value("Seconds", Double(avgMs) / 1000.0)
                                )
                                .foregroundStyle(BrandTheme.ink)
                                PointMark(
                                    x: .value("Round", index + 1),
                                    y: .value("Seconds", Double(avgMs) / 1000.0)
                                )
                                .foregroundStyle(BrandTheme.ink)
                            }
                        }
                        .frame(height: 150)
                    }
                }
            }
        }
    }

    private var recentRoundsList: some View {
        chartCard(title: "RECENT ROUNDS") {
            VStack(spacing: 0) {
                ForEach(Array(rounds.reversed().prefix(20))) { round in
                    HStack(spacing: 12) {
                        Text(formatDate(round.timestamp))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(BrandTheme.muted)
                            .frame(width: 135, alignment: .leading)
                        Text(round.kind.label + (round.typingSlot.map { " \($0 + 1)" } ?? ""))
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundColor(BrandTheme.ink)
                        Text(round.origin.label)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(BrandTheme.blue)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(BrandTheme.paleBlue.opacity(0.45))
                            .cornerRadius(4)
                        Spacer()
                        Text(roundSummaryText(round))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(BrandTheme.ink)
                    }
                    .padding(.vertical, 8)
                    Divider()
                }
            }
        }
    }

    private func chartCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(BrandTheme.muted)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color.white)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(BrandTheme.border, lineWidth: 1)
        )
        .cornerRadius(8)
    }

    private func formatDate(_ date: Date) -> String {
        Self.dateFormatter.string(from: date)
    }

    private func roundSummaryText(_ round: RoundRecord) -> String {
        switch round.kind {
        case .typing:
            guard let t = round.typing else { return "—" }
            return "\(t.wordsPerMinute) WPM · \(t.accuracy)%"
        case .math:
            guard let m = round.math else { return "—" }
            let avg = m.averageResponseTimeMs.map { String(format: " · %.1fs avg", Double($0) / 1000.0) } ?? ""
            return "\(m.score) correct\(avg)"
        case .trivia:
            guard let tr = round.trivia else { return "—" }
            return "\(tr.totalScore) pts · \(tr.acceptedCount)/\(tr.items.count) matched"
        }
    }
}
