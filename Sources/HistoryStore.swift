import Combine
import Foundation

struct RoundRecord: Codable, Identifiable, Equatable {
    let id: UUID
    let timestamp: Date
    let origin: SessionOrigin
    let warmupSessionId: UUID?
    let kind: RoundKind
    let typingSlot: Int?
    let typing: TypingMetrics?
    let math: MathRoundSummary?
    let trivia: TriviaRoundSummary?

    static func typingRecord(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        origin: SessionOrigin,
        warmupSessionId: UUID?,
        slot: Int,
        metrics: TypingMetrics
    ) -> RoundRecord {
        RoundRecord(
            id: id,
            timestamp: timestamp,
            origin: origin,
            warmupSessionId: warmupSessionId,
            kind: .typing,
            typingSlot: slot,
            typing: metrics,
            math: nil,
            trivia: nil
        )
    }

    static func mathRecord(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        origin: SessionOrigin,
        warmupSessionId: UUID?,
        summary: MathRoundSummary
    ) -> RoundRecord {
        RoundRecord(
            id: id,
            timestamp: timestamp,
            origin: origin,
            warmupSessionId: warmupSessionId,
            kind: .math,
            typingSlot: nil,
            typing: nil,
            math: summary,
            trivia: nil
        )
    }

    static func triviaRecord(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        origin: SessionOrigin,
        warmupSessionId: UUID?,
        summary: TriviaRoundSummary
    ) -> RoundRecord {
        RoundRecord(
            id: id,
            timestamp: timestamp,
            origin: origin,
            warmupSessionId: warmupSessionId,
            kind: .trivia,
            typingSlot: nil,
            typing: nil,
            math: nil,
            trivia: summary
        )
    }
}

struct WarmupCompletion: Codable, Identifiable, Equatable {
    let id: UUID
    let completedAt: Date
    let typing1WPM: Int
    let typing2WPM: Int
    let mathScore: Int
    let triviaScore: Int
}

struct HistoryData: Codable, Equatable {
    var rounds: [RoundRecord] = []
    var completedWarmups: [WarmupCompletion] = []
    var recentTriviaPromptIds: [String] = []
}

final class HistoryStore: ObservableObject {
    @Published private(set) var data: HistoryData
    let fileURL: URL

    static var defaultFileURL: URL {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return support
            .appendingPathComponent("Cue", isDirectory: true)
            .appendingPathComponent("history.json")
    }

    static var legacyFileURL: URL {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return support
            .appendingPathComponent("Brain Warmup", isDirectory: true)
            .appendingPathComponent("history.json")
    }

    @discardableResult
    static func migrateLegacyHistoryIfNeeded(from legacyURL: URL, to targetURL: URL) -> Bool {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: targetURL.path),
              fm.fileExists(atPath: legacyURL.path) else {
            return false
        }
        do {
            try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: legacyURL, to: targetURL)
            NSLog("Cue migrated existing history from Brain Warmup to Cue.")
            return true
        } catch {
            NSLog("Cue could not migrate legacy history: %@", error.localizedDescription)
            return false
        }
    }

    init(fileURL: URL = HistoryStore.defaultFileURL, legacyURL: URL? = HistoryStore.legacyFileURL) {
        self.fileURL = fileURL
        if fileURL == Self.defaultFileURL, let legacyURL {
            Self.migrateLegacyHistoryIfNeeded(from: legacyURL, to: fileURL)
        }
        self.data = Self.load(from: fileURL)
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func load(from url: URL) -> HistoryData {
        guard FileManager.default.fileExists(atPath: url.path) else { return HistoryData() }
        do {
            let raw = try Data(contentsOf: url)
            if raw.isEmpty { return HistoryData() }
            do {
                return try makeDecoder().decode(HistoryData.self, from: raw)
            } catch {
                backupCorruptFile(at: url, reason: error.localizedDescription)
                return HistoryData()
            }
        } catch {
            backupCorruptFile(at: url, reason: error.localizedDescription)
            return HistoryData()
        }
    }

    private static func backupCorruptFile(at url: URL, reason: String) {
        let formatter = ISO8601DateFormatter()
        let stamp = formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let backupURL = url.deletingLastPathComponent()
            .appendingPathComponent("history.corrupt-\(stamp)-\(UUID().uuidString.prefix(6)).json")
        do {
            try FileManager.default.copyItem(at: url, to: backupURL)
            NSLog("Cue backed up unreadable history to %@ (%@)", backupURL.lastPathComponent, reason)
        } catch {
            NSLog("Cue could not back up unreadable history (%@): %@", reason, error.localizedDescription)
        }
    }

    private func persist() {
        do {
            let folder = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoded = try Self.makeEncoder().encode(data)
            try encoded.write(to: fileURL, options: .atomic)
        } catch {
            NSLog("Cue failed to save history: %@", error.localizedDescription)
        }
    }

    func recordRound(_ round: RoundRecord) {
        data.rounds.append(round)
        if let trivia = round.trivia {
            let usedIds = trivia.items.map { $0.promptId }
            data.recentTriviaPromptIds = TriviaSelector.updatedRecentIds(
                existing: data.recentTriviaPromptIds,
                added: usedIds
            )
        }
        persist()
    }

    func recordWarmupCompletion(
        sessionId: UUID,
        completedAt: Date = Date()
    ) {
        guard !data.completedWarmups.contains(where: { $0.id == sessionId }) else { return }
        let sessionRounds = data.rounds.filter { $0.origin == .warmup && $0.warmupSessionId == sessionId }
        guard let typing1 = sessionRounds.first(where: { $0.kind == .typing && $0.typingSlot == 0 })?.typing,
              let typing2 = sessionRounds.first(where: { $0.kind == .typing && $0.typingSlot == 1 })?.typing,
              let math = sessionRounds.first(where: { $0.kind == .math })?.math,
              let trivia = sessionRounds.first(where: { $0.kind == .trivia })?.trivia else {
            return
        }
        data.completedWarmups.append(
            WarmupCompletion(
                id: sessionId,
                completedAt: completedAt,
                typing1WPM: typing1.wordsPerMinute,
                typing2WPM: typing2.wordsPerMinute,
                mathScore: math.score,
                triviaScore: trivia.totalScore
            )
        )
        persist()
    }

    func filteredRounds(
        range: HistoryRange = .month,
        origin: HistoryOriginFilter = .all,
        now: Date = Date()
    ) -> [RoundRecord] {
        let cutoff: Date? = range.days.flatMap {
            Calendar.current.date(byAdding: .day, value: -$0, to: now)
        }
        return data.rounds
            .filter { round in
                if let cutoff, round.timestamp < cutoff { return false }
                return origin.matches(round.origin)
            }
            .sorted { $0.timestamp < $1.timestamp }
    }

    func filteredWarmups(range: HistoryRange = .month, now: Date = Date()) -> [WarmupCompletion] {
        let cutoff: Date? = range.days.flatMap {
            Calendar.current.date(byAdding: .day, value: -$0, to: now)
        }
        return data.completedWarmups
            .filter { warmup in
                guard let cutoff else { return true }
                return warmup.completedAt >= cutoff
            }
            .sorted { $0.completedAt < $1.completedAt }
    }
}
