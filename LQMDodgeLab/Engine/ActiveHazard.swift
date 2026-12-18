import SceneKit
import UIKit
import simd

/// Loại mô phỏng cụ thể cho từng thực thể chiêu thức 3D đang hoạt động trong đấu trường.
enum HazardBehavior {
    case linear
    case sniper(lockRatio: Float, locked: Bool)
    case boomerang(maxDistance: Float, returning: Bool, pauseTimer: Float)
    case explosiveOrb(targetPos: SIMD2<Float>, splashRadius: Float, detonated: Bool, blastTimer: Float)
    case delayedAoE(blastDuration: Float)
    case corridor(length: Float, halfWidth: Float, blastDuration: Float)
    case bezierArc(p0: SIMD2<Float>, p1: SIMD2<Float>, p2: SIMD2<Float>, travelDuration: Float, elapsedTravel: Float)
}

enum HazardPhase {
    case telegraph
    case active
    case finished
}

enum Projectile3DStyle {
    case bolt
    case orb
    case crescent
}

/// Thực thể chiêu thức 3D lưu liên tiếp trong mảng phẳng — cực nhẹ CPU và cache-friendly.
struct ActiveHazard3D {
    let heroID: String
    let heroName: String
    let baseScore: Int
    let color: UIColor
    let hitRadius: Float
    let speed: Float
    let telegraphDuration: Float
    let countsTowardScore: Bool
    let projectileStyle: Projectile3DStyle

    var phase: HazardPhase = .telegraph
    var phaseTimer: Float = 0
    var origin: SIMD2<Float>
    var position: SIMD2<Float>
    var previousPosition: SIMD2<Float>
    var direction: SIMD2<Float>
    var behavior: HazardBehavior

    var hasHitPlayer: Bool = false
    var triggeredNearMiss: Bool = false

    /// Các node 3D mượn từ Node3DPool (tự trả về pool ngay khi chiêu kết thúc).
    var projectileNode: SCNNode?
    var telegraphNode: SCNNode?
    var fillNode: SCNNode?
    var eruptionNode: SCNNode?
}

extension SkillColorRGBA {
    var uiColor: UIColor {
        UIColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: CGFloat(a))
    }
}
