import SpriteKit
import UIKit
import simd

/// Loại mô phỏng cụ thể cho từng thực thể chiêu thức đang hoạt động trong đấu trường.
enum HazardBehavior {
    /// Bay thẳng đơn giản (Grakk, Raz, Yorn, Tulen tia, Natalya tia)
    case linear
    /// Ngắm laser đuổi nhẹ rồi khóa mục tiêu trước khi bắn siêu tốc (Elsu)
    case sniper(lockRatio: Float, locked: Bool)
    /// Bay đi đạt maxDistance rồi quay về điểm xuất phát (Krixi)
    case boomerang(maxDistance: Float, returning: Bool, pauseTimer: Float)
    /// Bay đến đích targetPos rồi kích hoạt vùng nổ vòng tròn splashRadius (Gildur, Liliana)
    case explosiveOrb(targetPos: SIMD2<Float>, splashRadius: Float, detonated: Bool, blastTimer: Float)
    /// Cảnh báo vòng tròn tại chỗ rồi nổ sau telegraphDuration (Điêu Thuyền, Ilumia, Iggy, Lorion)
    case delayedAoE(blastDuration: Float)
    /// Hành lang chữ nhật cảnh báo rồi quét sát thương (Murad, Dirak)
    case corridor(length: Float, halfWidth: Float, blastDuration: Float)
    /// Lưỡi cắt cong theo đường Bézier bậc 2 hội tụ tại giao điểm (Yue)
    case bezierArc(p0: SIMD2<Float>, p1: SIMD2<Float>, p2: SIMD2<Float>, travelDuration: Float, elapsedTravel: Float)
}

enum HazardPhase {
    case telegraph
    case active
    case finished
}

/// Thực thể chiêu thức dạng struct lưu liên tiếp trong mảng — cache-friendly và cực nhẹ CPU.
struct ActiveHazard {
    let heroID: String
    let heroName: String
    let baseScore: Int
    let color: UIColor
    let hitRadius: Float
    let speed: Float
    let telegraphDuration: Float
    let countsTowardScore: Bool

    var phase: HazardPhase = .telegraph
    var phaseTimer: Float = 0
    var origin: SIMD2<Float>
    var position: SIMD2<Float>
    var previousPosition: SIMD2<Float>
    var direction: SIMD2<Float>
    var behavior: HazardBehavior

    var hasHitPlayer: Bool = false
    var triggeredNearMiss: Bool = false
    var minDistanceObserved: Float = .greatestFiniteMagnitude

    /// Các SKSpriteNode mượn từ SpritePool (sẽ trả về pool khi finished).
    var mainNode: SKSpriteNode?
    var telegraphNode: SKSpriteNode?
    var fillNode: SKSpriteNode?
}

extension SkillColorRGBA {
    var uiColor: UIColor {
        UIColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: CGFloat(a))
    }
}
