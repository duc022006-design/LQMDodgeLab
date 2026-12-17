import Foundation
import Combine

struct ScoreEntry: Identifiable, Codable, Equatable {
    let id: UUID
    let date: Date
    let score: Int
    let survivedSeconds: Int
    let skillsDodged: Int
    let modeLabel: String

    init(id: UUID = UUID(), date: Date = Date(), score: Int, survivedSeconds: Int, skillsDodged: Int, modeLabel: String) {
        self.id = id
        self.date = date
        self.score = score
        self.survivedSeconds = survivedSeconds
        self.skillsDodged = skillsDodged
        self.modeLabel = modeLabel
    }
}

struct HeroStatRecord: Codable, Equatable {
    var dodged: Int = 0
    var hits: Int = 0

    var total: Int { dodged + hits }
    var dodgeRate: Double {
        guard total > 0 else { return 0 }
        return Double(dodged) / Double(total)
    }
}

/// Lưu trữ thành tích cục bộ (Bảng xếp hạng cá nhân, Thử thách ngày, Tỷ lệ né theo từng tướng).
final class ScoreStore: ObservableObject {
    static let shared = ScoreStore()

    @Published private(set) var endlessBestScore: Int = 0
    @Published private(set) var endlessBestSeconds: Int = 0
    @Published private(set) var topScores: [ScoreEntry] = []
    @Published private(set) var dailyBestByDate: [String: Int] = [:]
    @Published private(set) var heroStats: [String: HeroStatRecord] = [:]
    @Published private(set) var totalSkillsDodged: Int = 0

    private let defaults = UserDefaults.standard
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private enum Keys {
        static let endlessBestScore = "lqm.score.endlessBest"
        static let endlessBestSeconds = "lqm.score.endlessSeconds"
        static let topScores = "lqm.score.topList"
        static let dailyBest = "lqm.score.dailyBest"
        static let heroStats = "lqm.score.heroStats"
        static let totalDodged = "lqm.score.totalDodged"
    }

    private init() {
        load()
    }

    func todayDailyBest() -> Int {
        dailyBestByDate[SplitMix64Generator.todayDateKey()] ?? 0
    }

    @discardableResult
    func recordRun(
        mode: GameMode,
        score: Int,
        survivedSeconds: Int,
        skillsDodged: Int,
        dodgedByHero: [String: Int],
        hitByHero: [String: Int]
    ) -> Bool {
        var isNewRecord = false
        totalSkillsDodged += skillsDodged

        for (heroID, count) in dodgedByHero {
            var stat = heroStats[heroID] ?? HeroStatRecord()
            stat.dodged += count
            heroStats[heroID] = stat
        }
        for (heroID, count) in hitByHero {
            var stat = heroStats[heroID] ?? HeroStatRecord()
            stat.hits += count
            heroStats[heroID] = stat
        }

        switch mode {
        case .endless:
            if score > endlessBestScore {
                endlessBestScore = score
                isNewRecord = true
            }
            if survivedSeconds > endlessBestSeconds {
                endlessBestSeconds = survivedSeconds
            }
            appendScoreEntry(ScoreEntry(
                score: score,
                survivedSeconds: survivedSeconds,
                skillsDodged: skillsDodged,
                modeLabel: "Sinh Tồn"
            ))
        case .dailyChallenge(let dateKey):
            let previous = dailyBestByDate[dateKey] ?? 0
            if score > previous {
                dailyBestByDate[dateKey] = score
                isNewRecord = true
            }
            appendScoreEntry(ScoreEntry(
                score: score,
                survivedSeconds: survivedSeconds,
                skillsDodged: skillsDodged,
                modeLabel: "Ngày \(dateKey)"
            ))
        case .customPractice:
            // Chế độ luyện tập không ghi đè kỷ lục Sinh tồn/Thử thách ngày
            break
        }

        save()
        return isNewRecord
    }

    func resetAll() {
        endlessBestScore = 0
        endlessBestSeconds = 0
        topScores = []
        dailyBestByDate = [:]
        heroStats = [:]
        totalSkillsDodged = 0
        save()
    }

    private func appendScoreEntry(_ entry: ScoreEntry) {
        topScores.append(entry)
        topScores.sort { $0.score > $1.score }
        if topScores.count > 20 {
            topScores = Array(topScores.prefix(20))
        }
    }

    private func load() {
        endlessBestScore = defaults.integer(forKey: Keys.endlessBestScore)
        endlessBestSeconds = defaults.integer(forKey: Keys.endlessBestSeconds)
        totalSkillsDodged = defaults.integer(forKey: Keys.totalDodged)

        if let data = defaults.data(forKey: Keys.topScores),
           let list = try? decoder.decode([ScoreEntry].self, from: data) {
            topScores = list
        }
        if let data = defaults.data(forKey: Keys.dailyBest),
           let dict = try? decoder.decode([String: Int].self, from: data) {
            dailyBestByDate = dict
        }
        if let data = defaults.data(forKey: Keys.heroStats),
           let stats = try? decoder.decode([String: HeroStatRecord].self, from: data) {
            heroStats = stats
        }
    }

    private func save() {
        defaults.set(endlessBestScore, forKey: Keys.endlessBestScore)
        defaults.set(endlessBestSeconds, forKey: Keys.endlessBestSeconds)
        defaults.set(totalSkillsDodged, forKey: Keys.totalDodged)

        if let data = try? encoder.encode(topScores) {
            defaults.set(data, forKey: Keys.topScores)
        }
        if let data = try? encoder.encode(dailyBestByDate) {
            defaults.set(data, forKey: Keys.dailyBest)
        }
        if let data = try? encoder.encode(heroStats) {
            defaults.set(data, forKey: Keys.heroStats)
        }
    }
}
