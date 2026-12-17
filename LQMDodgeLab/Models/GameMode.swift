import Foundation

/// Chế độ chơi trong đấu trường tập né chiêu.
enum GameMode: Equatable, Hashable {
    /// Sinh tồn tăng tốc dần theo thời gian (giống chế độ chuẩn của Sổ tay LQM)
    case endless
    /// Thử thách ngày dùng seed cố định theo ngày YYYY-MM-DD
    case dailyChallenge(dateKey: String)
    /// Luyện riêng 1 hoặc nhiều tướng tùy chọn tốc độ & số máu
    case customPractice(PracticeConfig)

    var displayTitle: String {
        switch self {
        case .endless:
            return "Sinh Tồn"
        case .dailyChallenge(let dateKey):
            return "Thử Thách Ngày (\(dateKey))"
        case .customPractice:
            return "Luyện Tướng Riêng"
        }
    }

    var shortBadge: String {
        switch self {
        case .endless: return "SINH TỒN"
        case .dailyChallenge: return "THỬ THÁCH NGÀY"
        case .customPractice: return "LUYỆN TẬP"
        }
    }
}

/// Cấu hình cho chế độ luyện tướng riêng.
struct PracticeConfig: Codable, Equatable, Hashable {
    var selectedHeroIDs: [String]
    var speedMultiplier: Float
    var infiniteHealth: Bool
    var showHitboxGuides: Bool

    static let `default` = PracticeConfig(
        selectedHeroIDs: ["grakk_hook", "elsu_snipe", "yue_scissor", "dieuthuyen_freeze"],
        speedMultiplier: 1.0,
        infiniteHealth: false,
        showHitboxGuides: true
    )
}

/// Bộ sinh số ngẫu nhiên tất định SplitMix64 (nhẹ, không cấp phát, dùng cho Thử Thách Ngày).
struct SplitMix64Generator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func nextFloat(in range: ClosedRange<Float>) -> Float {
        let unit = Float(next() >> 40) / Float(1 << 24)
        return range.lowerBound + unit * (range.upperBound - range.lowerBound)
    }

    mutating func nextInt(upperBound: Int) -> Int {
        guard upperBound > 1 else { return 0 }
        return Int(next() % UInt64(upperBound))
    }

    /// Tạo seed ổn định theo chuỗi ngày địa phương `YYYY-MM-DD`.
    static func seed(forDateKey key: String) -> UInt64 {
        var hash: UInt64 = 14695981039346656037
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return hash
    }

    static func todayDateKey(date: Date = Date()) -> String {
        let calendar = Calendar.current
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 2026
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }
}

/// Kết quả tổng kết sau mỗi lượt tập.
struct RunSummary: Equatable {
    let mode: GameMode
    let score: Int
    let survivedSeconds: Int
    let skillsDodged: Int
    let nearMissCount: Int
    let hitsTaken: Int
    let isNewRecord: Bool
    let dodgedByHero: [String: Int]
    let hitByHero: [String: Int]
}
