import SceneKit
import UIKit
import simd

/// 5 phong cách hiển thị chiêu thức 3D chuẩn tỉ lệ 1:1 mét cho toàn bộ 16 vị tướng Liên Quân + 3 bài tập Benchmark.
enum MOBASkillVisualStyle: String, CaseIterable, Hashable {
    case bolt       // Móc xích Grakk, Tên thần Yorn, Đạn bắn tỉa Elsu, Tia sét Tulen, Bóng ma Natalya
    case orb        // Cầu lửa Raz, Đạn vàng Gildur, Hồ quang đạn Liliana, Lôi cầu Lorion
    case crescent   // Cắt Không Gian Yue, Bướm Ảo Krixi
    case corridor   // Ảo Ảnh Trảm Murad, Thiên Hỏa Trận Dirak
    case aoe        // Tuyết Liên Điêu Thuyền, Thần Trận Ilumia, Hỏa Bộc Iggy
}

/// 3 mẫu bài tập Benchmark phản xạ cốt lõi chuẩn tỉ lệ thực 1:1 mét.
enum MOBABenchmarkArchetype: String, CaseIterable, Identifiable {
    /// Móc xích / Đạn thẳng tốc độ cao (~20.0 m/s, tầm 14.5m, vạch cảnh báo chữ nhật lấp đầy 0->1 + móc xích 3D kéo dây)
    case highSpeedHookLinear
    /// Vòng tròn AoE trễ 0.60s (bán kính 2.10m, vòng nạp tiến trình 0->1 dưới đất rồi nổ cột pha lê 3D)
    case delayedCircularAoE
    /// Ngắm khóa Laser Bắn Tỉa (theo dấu mục tiêu rồi khóa cứng tia laser đỏ rực 0.30s, bắn đạn siêu tốc 42.0 m/s)
    case sniperLaserLock

    var id: String { rawValue }
}

/// Cấu hình thông số vật lý 1:1 mét (m, m/s, giây) cho từng vị tướng trong `HeroSkillDefinition`.
struct MOBASkillMeterProfile {
    let heroID: String
    let heroName: String
    let visualStyle: MOBASkillVisualStyle
    let telegraphSeconds: Float
    /// Thời gian khóa cứng tia laser trước khi khai hỏa (chỉ dùng cho `.sniperLock`, chuẩn `0.30s`).
    let sniperLockWindowSeconds: Float
    let speedMetersPerSec: Float
    let rangeMeters: Float
    /// Bán kính sát thương (với đạn/AoE) hoặc nửa bề rộng hành lang (với `corridorSweep`).
    let radiusMeters: Float
    let splashRadiusMeters: Float
    let isChainedHook: Bool
    let isHighVelocityTracer: Bool

    /// Quy đổi toàn bộ 16 tướng từ `HeroSkillDefinition` sang chuẩn vật lý 1:1 mét của Đường Giữa Liên Quân.
    static func from(hero def: HeroSkillDefinition, speedScale: Float = 1.0) -> MOBASkillMeterProfile {
        let clampedScale = max(0.5, min(1.75, speedScale))
        let teleScale: Float = 0.85 + 0.15 * clampedScale

        switch def.id {
        case "grakk_hook":
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .bolt,
                telegraphSeconds: 0.44 / teleScale, sniperLockWindowSeconds: 0,
                speedMetersPerSec: 20.0 * clampedScale, rangeMeters: 14.8,
                radiusMeters: 0.56, splashRadiusMeters: 0,
                isChainedHook: true, isHighVelocityTracer: false
            )
        case "raz_fireball":
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .orb,
                telegraphSeconds: 0.36 / teleScale, sniperLockWindowSeconds: 0,
                speedMetersPerSec: 18.2 * clampedScale, rangeMeters: 14.0,
                radiusMeters: 0.68, splashRadiusMeters: 0,
                isChainedHook: false, isHighVelocityTracer: false
            )
        case "elsu_snipe":
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .bolt,
                telegraphSeconds: max(0.52, 0.88 / teleScale), sniperLockWindowSeconds: 0.30,
                speedMetersPerSec: 42.0 * clampedScale, rangeMeters: 22.0,
                radiusMeters: 0.42, splashRadiusMeters: 0,
                isChainedHook: false, isHighVelocityTracer: true
            )
        case "krixi_butterfly":
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .crescent,
                telegraphSeconds: 0.36 / teleScale, sniperLockWindowSeconds: 0,
                speedMetersPerSec: 15.8 * clampedScale, rangeMeters: 12.6,
                radiusMeters: 0.64, splashRadiusMeters: 0,
                isChainedHook: false, isHighVelocityTracer: false
            )
        case "natalya_bolts":
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .bolt,
                telegraphSeconds: 0.42 / teleScale, sniperLockWindowSeconds: 0,
                speedMetersPerSec: 17.2 * clampedScale, rangeMeters: 14.2,
                radiusMeters: 0.46, splashRadiusMeters: 0,
                isChainedHook: false, isHighVelocityTracer: false
            )
        case "dieuthuyen_freeze":
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .aoe,
                telegraphSeconds: 0.62 / teleScale, sniperLockWindowSeconds: 0,
                speedMetersPerSec: 0, rangeMeters: 12.0,
                radiusMeters: 2.05, splashRadiusMeters: 2.05,
                isChainedHook: false, isHighVelocityTracer: false
            )
        case "tulen_lightning":
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .bolt,
                telegraphSeconds: 0.36 / teleScale, sniperLockWindowSeconds: 0,
                speedMetersPerSec: 18.8 * clampedScale, rangeMeters: 13.8,
                radiusMeters: 0.46, splashRadiusMeters: 0,
                isChainedHook: false, isHighVelocityTracer: false
            )
        case "yorn_arrow":
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .bolt,
                telegraphSeconds: 0.48 / teleScale, sniperLockWindowSeconds: 0,
                speedMetersPerSec: 23.5 * clampedScale, rangeMeters: 20.0,
                radiusMeters: 0.62, splashRadiusMeters: 0,
                isChainedHook: false, isHighVelocityTracer: false
            )
        case "gildur_goldblast":
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .orb,
                telegraphSeconds: 0.40 / teleScale, sniperLockWindowSeconds: 0,
                speedMetersPerSec: 16.8 * clampedScale, rangeMeters: 12.8,
                radiusMeters: 0.48, splashRadiusMeters: 1.90,
                isChainedHook: false, isHighVelocityTracer: false
            )
        case "liliana_orb":
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .orb,
                telegraphSeconds: 0.42 / teleScale, sniperLockWindowSeconds: 0,
                speedMetersPerSec: 14.2 * clampedScale, rangeMeters: 12.2,
                radiusMeters: 0.52, splashRadiusMeters: 2.15,
                isChainedHook: false, isHighVelocityTracer: false
            )
        case "yue_scissor":
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .crescent,
                telegraphSeconds: 0.54 / teleScale, sniperLockWindowSeconds: 0,
                speedMetersPerSec: 18.6 * clampedScale, rangeMeters: 13.6,
                radiusMeters: 0.52, splashRadiusMeters: 0,
                isChainedHook: false, isHighVelocityTracer: false
            )
        case "iggy_mortar":
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .aoe,
                telegraphSeconds: 0.60 / teleScale, sniperLockWindowSeconds: 0,
                speedMetersPerSec: 0, rangeMeters: 13.0,
                radiusMeters: 1.82, splashRadiusMeters: 1.82,
                isChainedHook: false, isHighVelocityTracer: false
            )
        case "murad_corridor":
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .corridor,
                telegraphSeconds: 0.58 / teleScale, sniperLockWindowSeconds: 0,
                speedMetersPerSec: 0, rangeMeters: 15.5,
                radiusMeters: 1.05, splashRadiusMeters: 0,
                isChainedHook: false, isHighVelocityTracer: false
            )
        case "dirak_wave":
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .corridor,
                telegraphSeconds: 0.68 / teleScale, sniperLockWindowSeconds: 0,
                speedMetersPerSec: 0, rangeMeters: 16.0,
                radiusMeters: 1.32, splashRadiusMeters: 0,
                isChainedHook: false, isHighVelocityTracer: false
            )
        case "lorion_orb":
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .aoe,
                telegraphSeconds: 0.68 / teleScale, sniperLockWindowSeconds: 0,
                speedMetersPerSec: 0, rangeMeters: 12.5,
                radiusMeters: 2.35, splashRadiusMeters: 2.35,
                isChainedHook: false, isHighVelocityTracer: false
            )
        default: // ilumia_global & bất kỳ tướng mở rộng nào
            return MOBASkillMeterProfile(
                heroID: def.id, heroName: def.heroName, visualStyle: .aoe,
                telegraphSeconds: 0.60 / teleScale, sniperLockWindowSeconds: 0,
                speedMetersPerSec: 0, rangeMeters: 20.0,
                radiusMeters: 1.92, splashRadiusMeters: 1.92,
                isChainedHook: false, isHighVelocityTracer: false
            )
        }
    }
}

/// Sự kiện trả về mỗi khung hình khi dùng bộ mô phỏng chiêu thức 1:1m tích hợp sẵn trong `MOBASkillVFXManager`.
enum MOBASkillResolutionEvent {
    case playerHit(heroID: String, heroName: String, impactXZ: SIMD2<Float>, color: UIColor)
    case skillDodged(heroID: String, heroName: String, baseScore: Int, nearMiss: Bool)
    case sniperLocked(heroID: String, originXZ: SIMD2<Float>, directionXZ: SIMD2<Float>)
}

// MARK: - Pooled Ground Telegraph Decal Handles (`y = 0.025m` + Real-Time 0.0 -> 1.0 Progress Sweep)

/// Decal vạch cảnh báo kỹ năng định hướng sát mặt đất (`y = 0.025m`), viền phát sáng sắc nét + thanh nạp tiến trình `0.0 -> 1.0`.
final class MOBALinearTelegraphDecal {
    enum FillMode {
        case lengthSweep    // Thanh năng lượng dâng dọc từ chân tướng tung chiêu tới đầu mũi tên (0 -> length)
        case lateralExpand  // Thanh năng lượng nở rộng từ trục tâm ra hai mép hành lang (0 -> width)
    }

    let rootNode = SCNNode()
    fileprivate let borderScalePivot = SCNNode()
    fileprivate let fillScalePivot = SCNNode()
    fileprivate let borderMaterial = SCNMaterial()
    fileprivate let fillMaterial = SCNMaterial()
    fileprivate var widthMeters: Float = 1.1
    fileprivate var lengthMeters: Float = 14.0
    fileprivate var fillMode: FillMode = .lengthSweep

    fileprivate init(borderTexture: UIImage, fillTexture: UIImage) {
        rootNode.name = "moba_linear_telegraph_decal"
        rootNode.isHidden = true

        // Plane 1x1m xoay -90° quanh trục X, tịnh tiến +0.5m theo +Z để gốc (0,0,0) nằm tại chân người bắn,
        // hướng thẳng dọc trục +Z cục bộ (`eulerAngles.y = atan2(dir.x, dir.y)`).
        borderMaterial.lightingModel = .constant
        borderMaterial.diffuse.contents = borderTexture
        borderMaterial.writesToDepthBuffer = false
        borderMaterial.blendMode = .add

        let borderPlane = SCNPlane(width: 1.0, height: 1.0)
        borderPlane.materials = [borderMaterial]
        let borderMesh = SCNNode(geometry: borderPlane)
        borderMesh.eulerAngles.x = -.pi * 0.5
        borderMesh.position = SCNVector3(0, 0, 0.5)
        borderMesh.castsShadow = false
        borderScalePivot.addChildNode(borderMesh)
        rootNode.addChildNode(borderScalePivot)

        fillMaterial.lightingModel = .constant
        fillMaterial.diffuse.contents = fillTexture
        fillMaterial.writesToDepthBuffer = false
        fillMaterial.blendMode = .add

        let fillPlane = SCNPlane(width: 1.0, height: 1.0)
        fillPlane.materials = [fillMaterial]
        let fillMesh = SCNNode(geometry: fillPlane)
        fillMesh.eulerAngles.x = -.pi * 0.5
        fillMesh.position = SCNVector3(0, 0, 0.5)
        fillMesh.castsShadow = false
        fillScalePivot.position = SCNVector3(0, 0.002, 0) // y = 0.027m chống z-fighting
        fillScalePivot.addChildNode(fillMesh)
        rootNode.addChildNode(fillScalePivot)
    }

    func configure(
        originXZ: SIMD2<Float>,
        directionXZ: SIMD2<Float>,
        lengthMeters: Float,
        widthMeters: Float,
        color: UIColor,
        fillMode: FillMode = .lengthSweep
    ) {
        self.lengthMeters = max(0.3, lengthMeters)
        self.widthMeters = max(0.12, widthMeters)
        self.fillMode = fillMode

        rootNode.position = SCNVector3(originXZ.x, 0.025, originXZ.y)
        rootNode.eulerAngles.y = atan2(directionXZ.x, directionXZ.y)
        borderScalePivot.scale = SCNVector3(self.widthMeters, 1.0, self.lengthMeters)

        borderMaterial.multiply.contents = color
        fillMaterial.multiply.contents = color
        updateProgress(0.02)
    }

    /// Cập nhật tiến trình gồng chiêu `0.0 -> 1.0` theo thời gian thực.
    func updateProgress(_ rawProgress: Float) {
        let p = max(0.0, min(1.0, rawProgress))
        switch fillMode {
        case .lengthSweep:
            fillScalePivot.scale = SCNVector3(
                widthMeters * 0.88,
                1.0,
                max(0.04, lengthMeters * p)
            )
        case .lateralExpand:
            fillScalePivot.scale = SCNVector3(
                max(0.03, widthMeters * p),
                1.0,
                lengthMeters
            )
        }
        rootNode.opacity = CGFloat(0.68 + 0.32 * p)
        fillScalePivot.opacity = CGFloat(0.45 + 0.55 * p)
    }
}

/// Decal vòng tròn cảnh báo AoE sát mặt đất (`y = 0.025m`), viền đỏ/màu nguyên tố sắc nét + đĩa quét nạp `0.0 -> 1.0`.
final class MOBACircleTelegraphDecal {
    let rootNode = SCNNode()
    fileprivate let outerRingPivot = SCNNode()
    fileprivate let innerFillPivot = SCNNode()
    fileprivate let sweepReticlePivot = SCNNode()
    fileprivate let outerMaterial = SCNMaterial()
    fileprivate let fillMaterial = SCNMaterial()
    fileprivate let reticleMaterial = SCNMaterial()
    fileprivate var diameterMeters: Float = 4.0

    fileprivate init(ringTexture: UIImage, fillTexture: UIImage, sweepReticleTexture: UIImage) {
        rootNode.name = "moba_circle_telegraph_decal"
        rootNode.isHidden = true

        outerMaterial.lightingModel = .constant
        outerMaterial.diffuse.contents = ringTexture
        outerMaterial.writesToDepthBuffer = false
        outerMaterial.blendMode = .add

        let outerPlane = SCNPlane(width: 1.0, height: 1.0)
        outerPlane.materials = [outerMaterial]
        let outerMesh = SCNNode(geometry: outerPlane)
        outerMesh.eulerAngles.x = -.pi * 0.5
        outerMesh.castsShadow = false
        outerRingPivot.addChildNode(outerMesh)
        rootNode.addChildNode(outerRingPivot)

        fillMaterial.lightingModel = .constant
        fillMaterial.diffuse.contents = fillTexture
        fillMaterial.writesToDepthBuffer = false
        fillMaterial.blendMode = .add

        let fillPlane = SCNPlane(width: 1.0, height: 1.0)
        fillPlane.materials = [fillMaterial]
        let fillMesh = SCNNode(geometry: fillPlane)
        fillMesh.eulerAngles.x = -.pi * 0.5
        fillMesh.castsShadow = false
        innerFillPivot.position = SCNVector3(0, 0.002, 0) // y = 0.027m
        innerFillPivot.addChildNode(fillMesh)
        rootNode.addChildNode(innerFillPivot)

        reticleMaterial.lightingModel = .constant
        reticleMaterial.diffuse.contents = sweepReticleTexture
        reticleMaterial.writesToDepthBuffer = false
        reticleMaterial.blendMode = .add

        let reticlePlane = SCNPlane(width: 1.0, height: 1.0)
        reticlePlane.materials = [reticleMaterial]
        let reticleMesh = SCNNode(geometry: reticlePlane)
        reticleMesh.eulerAngles.x = -.pi * 0.5
        reticleMesh.castsShadow = false
        sweepReticlePivot.position = SCNVector3(0, 0.003, 0) // y = 0.028m
        sweepReticlePivot.addChildNode(reticleMesh)
        rootNode.addChildNode(sweepReticlePivot)
    }

    func configure(centerXZ: SIMD2<Float>, radiusMeters: Float, color: UIColor) {
        self.diameterMeters = max(0.35, radiusMeters * 2.0)
        rootNode.position = SCNVector3(centerXZ.x, 0.025, centerXZ.y)
        outerRingPivot.scale = SCNVector3(diameterMeters, 1.0, diameterMeters)
        sweepReticlePivot.scale = SCNVector3(diameterMeters * 0.94, 1.0, diameterMeters * 0.94)

        outerMaterial.multiply.contents = color
        fillMaterial.multiply.contents = color
        reticleMaterial.multiply.contents = color
        updateProgress(0.02)
    }

    /// Cập nhật đĩa tiến trình nở từ tâm chạm vành ngoài + vòng quét cổ ngữ xoay `0 -> 360°` khi `progress` đạt `1.0`.
    func updateProgress(_ rawProgress: Float) {
        let p = max(0.0, min(1.0, rawProgress))
        let fillD = max(0.06, diameterMeters * p)
        innerFillPivot.scale = SCNVector3(fillD, 1.0, fillD)
        innerFillPivot.opacity = CGFloat(0.36 + 0.56 * p)
        sweepReticlePivot.eulerAngles.y = p * (.pi * 2.0)
        sweepReticlePivot.opacity = CGFloat(0.40 + 0.60 * p)
        rootNode.opacity = CGFloat(0.78 + 0.22 * p)
    }
}

/// Tia ngắm Laser Bắn Tỉa (`Elsu` / Benchmark Sniper): có cả đường laser mặt đất `y = 0.025m` lẫn tia laser nòng súng `y = 0.95m`.
final class MOBASniperLaserDecal {
    let rootNode = SCNNode()
    fileprivate let groundLaserPivot = SCNNode()
    fileprivate let groundChargePivot = SCNNode()
    fileprivate let airLaserPivot = SCNNode()
    fileprivate let groundMaterial = SCNMaterial()
    fileprivate let coreMaterial = SCNMaterial()
    fileprivate var lengthMeters: Float = 22.0

    fileprivate init(laserTexture: UIImage) {
        rootNode.name = "moba_sniper_laser_decal"
        rootNode.isHidden = true

        groundMaterial.lightingModel = .constant
        groundMaterial.diffuse.contents = laserTexture
        groundMaterial.writesToDepthBuffer = false
        groundMaterial.blendMode = .add

        let groundPlane = SCNPlane(width: 1.0, height: 1.0)
        groundPlane.materials = [groundMaterial]
        let groundMesh = SCNNode(geometry: groundPlane)
        groundMesh.eulerAngles.x = -.pi * 0.5
        groundMesh.position = SCNVector3(0, 0, 0.5)
        groundMesh.castsShadow = false
        groundLaserPivot.addChildNode(groundMesh)
        rootNode.addChildNode(groundLaserPivot)

        coreMaterial.lightingModel = .constant
        coreMaterial.diffuse.contents = UIColor.white
        coreMaterial.writesToDepthBuffer = false
        coreMaterial.blendMode = .add

        let chargePlane = SCNPlane(width: 1.0, height: 1.0)
        chargePlane.materials = [coreMaterial]
        let chargeMesh = SCNNode(geometry: chargePlane)
        chargeMesh.eulerAngles.x = -.pi * 0.5
        chargeMesh.position = SCNVector3(0, 0, 0.5)
        chargeMesh.castsShadow = false
        groundChargePivot.position = SCNVector3(0, 0.002, 0)
        groundChargePivot.addChildNode(chargeMesh)
        rootNode.addChildNode(groundChargePivot)

        // Tia laser mảnh ở tầm ngực (y = 0.94m) nối từ nòng súng Elsu xuyên dọc chiến trường
        let airCylinder = SCNCylinder(radius: 0.018, height: 1.0)
        airCylinder.radialSegmentCount = 6
        airCylinder.materials = [groundMaterial]
        let airMesh = SCNNode(geometry: airCylinder)
        airMesh.eulerAngles.x = .pi * 0.5
        airMesh.position = SCNVector3(0, 0.915, 0.5) // 0.025 + 0.915 = 0.94m trên mặt đất
        airMesh.castsShadow = false
        airLaserPivot.addChildNode(airMesh)
        rootNode.addChildNode(airLaserPivot)
    }

    func configure(originXZ: SIMD2<Float>, directionXZ: SIMD2<Float>, lengthMeters: Float, color: UIColor) {
        self.lengthMeters = max(1.0, lengthMeters)
        rootNode.position = SCNVector3(originXZ.x, 0.025, originXZ.y)
        groundMaterial.multiply.contents = color
        updateAim(directionXZ: directionXZ, progress: 0.0, isLocked: false)
    }

    func updateAim(directionXZ: SIMD2<Float>, progress: Float, isLocked: Bool) {
        let p = max(0.0, min(1.0, progress))
        rootNode.eulerAngles.y = atan2(directionXZ.x, directionXZ.y)

        if isLocked {
            // Khóa cứng 0.30s trước khi bắn: tia laser đỏ rực & lõi trắng sáng sắc lẹm cảnh báo Tốc Biến / Ngoặt gấp!
            groundLaserPivot.scale = SCNVector3(0.32, 1.0, lengthMeters)
            groundChargePivot.scale = SCNVector3(0.085, 1.0, lengthMeters)
            groundChargePivot.opacity = 0.96
            airLaserPivot.scale = SCNVector3(1.85, 1.85, lengthMeters)
            rootNode.opacity = 1.0
        } else {
            // Giai đoạn đang lia tâm ngắm bám theo tướng
            groundLaserPivot.scale = SCNVector3(0.16, 1.0, lengthMeters)
            groundChargePivot.scale = SCNVector3(0.035, 1.0, max(0.2, lengthMeters * p))
            groundChargePivot.opacity = 0.52
            airLaserPivot.scale = SCNVector3(1.0, 1.0, lengthMeters)
            rootNode.opacity = CGFloat(0.62 + 0.25 * p)
        }
    }
}

// MARK: - Main Skill VFX & 1:1m Benchmark Manager

/// Quản lý toàn bộ Decal cảnh báo sát đất (`y = 0.025m`, nạp tiến trình `0 -> 1`), Object Pool Đạn 3D / Vụ Nổ 3D tỉ lệ 1:1m
/// cho cả 3 bài tập Benchmark cốt lõi và toàn bộ 16 tướng Liên Quân trong `HeroSkillDefinition`.
final class MOBASkillVFXManager {

    private unowned let fxRoot: SCNNode
    private let thermal: ThermalManager

    // MARK: - Prewarmed Ground Telegraph Pools

    private var availableLinearDecals: [MOBALinearTelegraphDecal] = []
    private var availableCircleDecals: [MOBACircleTelegraphDecal] = []
    private var availableSniperDecals: [MOBASniperLaserDecal] = []

    // MARK: - Prewarmed 3D Projectile & Blast Node Pools (Reusing Node3DPool)

    private let boltPool: Node3DPool
    private let chainedHookPool: Node3DPool
    private let sniperTracerPool: Node3DPool
    private let orbPool: Node3DPool
    private let crescentPool: Node3DPool
    private let corridorWavePool: Node3DPool
    private let aoeEruptionPool: Node3DPool
    private let shockwavePool: Node3DPool

    // MARK: - Transient Timed Blasts & Shockwaves (Auto-Updated & Auto-Released)

    private struct TimedEffect {
        let node: SCNNode
        let poolKind: TimedPoolKind
        var elapsed: Float
        let duration: Float
        let startScaleXZ: Float
        let endScaleXZ: Float
    }

    private enum TimedPoolKind {
        case aoeEruption
        case corridorWave
        case shockwave
    }

    private var activeTimedEffects: [TimedEffect] = []

    // MARK: - Integrated 1:1 Meter Skill Instances (For Benchmark & 16-Hero Spawner)

    private enum ManagedSkillBehavior {
        case linear(rangeMeters: Float, isChainedHook: Bool, isSniperTracer: Bool)
        case sniper(rangeMeters: Float, lockWindowSeconds: Float, isLocked: Bool)
        case boomerang(maxRangeMeters: Float, returning: Bool, turnPauseTimer: Float)
        case explosiveOrb(targetXZ: SIMD2<Float>, splashRadiusMeters: Float)
        case delayedCircleAoE(radiusMeters: Float)
        case corridorSweep(lengthMeters: Float, halfWidthMeters: Float)
        case twinScissorBezier(p0: SIMD2<Float>, p1: SIMD2<Float>, p2: SIMD2<Float>, travelDuration: Float, elapsedTravel: Float)
    }

    private struct ManagedSkillInstance {
        let heroID: String
        let heroName: String
        let baseScore: Int
        let countsTowardScore: Bool
        let color: UIColor
        let visualStyle: MOBASkillVisualStyle
        let hitRadiusMeters: Float
        let speedMetersPerSec: Float
        let telegraphSeconds: Float

        var isTelegraphing: Bool = true
        var phaseTimer: Float = 0
        var originXZ: SIMD2<Float>
        var positionXZ: SIMD2<Float>
        var previousXZ: SIMD2<Float>
        var directionXZ: SIMD2<Float>
        var behavior: ManagedSkillBehavior

        var hasHitPlayer: Bool = false
        var triggeredNearMiss: Bool = false

        var linearDecal: MOBALinearTelegraphDecal?
        var circleDecal: MOBACircleTelegraphDecal?
        var sniperDecal: MOBASniperLaserDecal?
        var projectileNode: SCNNode?
    }

    private var activeManagedSkills: [ManagedSkillInstance] = []

    // MARK: - Shared Procedural Decal Textures

    private let linearBorderTexture: UIImage
    private let linearFillTexture: UIImage
    private let circleRingTexture: UIImage
    private let circleFillTexture: UIImage
    private let circleReticleTexture: UIImage
    private let sniperLaserTexture: UIImage

    // MARK: - Initialization

    init(fxRoot: SCNNode, thermal: ThermalManager = .shared) {
        self.fxRoot = fxRoot
        self.thermal = thermal

        let lBorder = Self.makeSharpLinearBorderTexture()
        let lFill = Self.makeLinearChargeFillTexture()
        let cRing = Self.makeSharpCircleBorderTexture()
        let cFill = Self.makeRadialProgressFillTexture()
        let cReticle = Self.makeRuneSweepReticleTexture()
        let sLaser = Self.makeSniperLaserTexture()

        self.linearBorderTexture = lBorder
        self.linearFillTexture = lFill
        self.circleRingTexture = cRing
        self.circleFillTexture = cFill
        self.circleReticleTexture = cReticle
        self.sniperLaserTexture = sLaser

        // Prewarm Ground Telegraph Decal Pools
        availableLinearDecals.reserveCapacity(18)
        for _ in 0..<18 {
            let d = MOBALinearTelegraphDecal(borderTexture: lBorder, fillTexture: lFill)
            fxRoot.addChildNode(d.rootNode)
            availableLinearDecals.append(d)
        }

        availableCircleDecals.reserveCapacity(16)
        for _ in 0..<16 {
            let d = MOBACircleTelegraphDecal(ringTexture: cRing, fillTexture: cFill, sweepReticleTexture: cReticle)
            fxRoot.addChildNode(d.rootNode)
            availableCircleDecals.append(d)
        }

        availableSniperDecals.reserveCapacity(6)
        for _ in 0..<6 {
            let d = MOBASniperLaserDecal(laserTexture: sLaser)
            fxRoot.addChildNode(d.rootNode)
            availableSniperDecals.append(d)
        }

        // 1. Standard 3D Bolt / Spear / Arrow Pool (local +Z forward)
        boltPool = Node3DPool(parent: fxRoot, prewarmCount: 20) {
            Self.buildBoltProjectileNode()
        }

        // 2. Specialized Chained Hook 3D Pool (Grakk / Benchmark 20 m/s Hook with 6 articulated chain links)
        chainedHookPool = Node3DPool(parent: fxRoot, prewarmCount: 6) {
            Self.buildChainedHookProjectileNode()
        }

        // 3. Specialized High-Speed Sniper Tracer Pool (Elsu / Benchmark 42 m/s Mach Streak)
        sniperTracerPool = Node3DPool(parent: fxRoot, prewarmCount: 6) {
            Self.buildSniperTracerNode()
        }

        // 4. 3D Energy Orb Pool (Raz / Gildur / Liliana)
        orbPool = Node3DPool(parent: fxRoot, prewarmCount: 14) {
            Self.buildOrbProjectileNode()
        }

        // 5. 3D Crescent Blade Pool (Yue / Krixi)
        crescentPool = Node3DPool(parent: fxRoot, prewarmCount: 12) {
            Self.buildCrescentProjectileNode()
        }

        // 6. 3D Corridor Energy Slash Wave Pool (Murad / Dirak)
        corridorWavePool = Node3DPool(parent: fxRoot, prewarmCount: 8) {
            Self.buildCorridorSlashNode()
        }

        // 7. 3D Crystal / Arcane Pillar Eruption Pool (Điêu Thuyền / Ilumia / Iggy / Lorion / Benchmark AoE)
        aoeEruptionPool = Node3DPool(parent: fxRoot, prewarmCount: 12) {
            Self.buildCrystalPillarEruptionNode()
        }

        // 8. Expanding 3D Shockwave Ring Pool
        shockwavePool = Node3DPool(parent: fxRoot, prewarmCount: 14) {
            Self.buildShockwaveTorusNode()
        }
    }

    // MARK: - Part A: Low-Level Pooled Telegraph & Projectile API (For External Hazard Controllers)

    func acquireLinearTelegraph(
        originXZ: SIMD2<Float>,
        directionXZ: SIMD2<Float>,
        lengthMeters: Float,
        widthMeters: Float,
        color: UIColor,
        fillMode: MOBALinearTelegraphDecal.FillMode = .lengthSweep
    ) -> MOBALinearTelegraphDecal {
        let decal: MOBALinearTelegraphDecal
        if let popped = availableLinearDecals.popLast() {
            decal = popped
        } else {
            decal = MOBALinearTelegraphDecal(borderTexture: linearBorderTexture, fillTexture: linearFillTexture)
            fxRoot.addChildNode(decal.rootNode)
        }
        decal.configure(
            originXZ: originXZ,
            directionXZ: directionXZ,
            lengthMeters: lengthMeters,
            widthMeters: widthMeters,
            color: color,
            fillMode: fillMode
        )
        decal.rootNode.isHidden = false
        return decal
    }

    func releaseLinearTelegraph(_ decal: MOBALinearTelegraphDecal?) {
        guard let decal else { return }
        decal.rootNode.isHidden = true
        availableLinearDecals.append(decal)
    }

    func acquireCircleTelegraph(
        centerXZ: SIMD2<Float>,
        radiusMeters: Float,
        color: UIColor
    ) -> MOBACircleTelegraphDecal {
        let decal: MOBACircleTelegraphDecal
        if let popped = availableCircleDecals.popLast() {
            decal = popped
        } else {
            decal = MOBACircleTelegraphDecal(
                ringTexture: circleRingTexture,
                fillTexture: circleFillTexture,
                sweepReticleTexture: circleReticleTexture
            )
            fxRoot.addChildNode(decal.rootNode)
        }
        decal.configure(centerXZ: centerXZ, radiusMeters: radiusMeters, color: color)
        decal.rootNode.isHidden = false
        return decal
    }

    func releaseCircleTelegraph(_ decal: MOBACircleTelegraphDecal?) {
        guard let decal else { return }
        decal.rootNode.isHidden = true
        availableCircleDecals.append(decal)
    }

    func acquireSniperTelegraph(
        originXZ: SIMD2<Float>,
        directionXZ: SIMD2<Float>,
        lengthMeters: Float,
        color: UIColor
    ) -> MOBASniperLaserDecal {
        let decal: MOBASniperLaserDecal
        if let popped = availableSniperDecals.popLast() {
            decal = popped
        } else {
            decal = MOBASniperLaserDecal(laserTexture: sniperLaserTexture)
            fxRoot.addChildNode(decal.rootNode)
        }
        decal.configure(originXZ: originXZ, directionXZ: directionXZ, lengthMeters: lengthMeters, color: color)
        decal.rootNode.isHidden = false
        return decal
    }

    func releaseSniperTelegraph(_ decal: MOBASniperLaserDecal?) {
        guard let decal else { return }
        decal.rootNode.isHidden = true
        availableSniperDecals.append(decal)
    }

    /// Mượn node đạn 3D tỉ lệ 1:1m theo đúng `MOBASkillVisualStyle` (hướng mặt dọc trục `+Z` cục bộ).
    func acquireProjectileNode(
        style: MOBASkillVisualStyle,
        radiusMeters: Float,
        color: UIColor,
        isChainedHook: Bool = false,
        isSniperTracer: Bool = false
    ) -> SCNNode {
        let node: SCNNode
        let scaleFactor: Float

        if isChainedHook {
            node = chainedHookPool.acquire()
            scaleFactor = max(0.85, radiusMeters / 0.55)
        } else if isSniperTracer {
            node = sniperTracerPool.acquire()
            scaleFactor = 1.0
        } else {
            switch style {
            case .bolt:
                node = boltPool.acquire()
                scaleFactor = max(0.75, radiusMeters / 0.50)
            case .orb, .aoe:
                node = orbPool.acquire()
                scaleFactor = max(0.75, radiusMeters / 0.55)
            case .crescent, .corridor:
                node = crescentPool.acquire()
                scaleFactor = max(0.80, radiusMeters / 0.56)
            }
        }

        node.scale = SCNVector3(scaleFactor, scaleFactor, scaleFactor)
        applyTint(color, to: node)
        return node
    }

    /// Cập nhật vị trí `(worldX, y = 0.88m, worldZ)`, góc hướng bay `+Z` và vị trí các mắt xích kéo theo (nếu là Móc Xích Grakk).
    func syncProjectileTransform(
        node: SCNNode,
        positionXZ: SIMD2<Float>,
        directionXZ: SIMD2<Float>,
        originXZ: SIMD2<Float>? = nil,
        isChainedHook: Bool = false,
        spinBoomerangDT: Float = 0
    ) {
        let flightHeight: Float = 0.88 // Ngang tầm ngực tướng 1.80m
        node.position = SCNVector3(positionXZ.x, flightHeight, positionXZ.y)

        if spinBoomerangDT > 0 {
            node.eulerAngles.y += spinBoomerangDT * 13.5
        } else {
            node.eulerAngles.y = atan2(directionXZ.x, directionXZ.y)
        }

        // Kéo giãn các mắt xích 3D dọc từ tay Grakk (`originXZ`) tới mũi móc đang bay (`positionXZ`)
        if isChainedHook, let originXZ {
            let dist = simd_distance(originXZ, positionXZ)
            let invScale = 1.0 / max(0.5, node.scale.z)
            for idx in 0..<6 {
                if let link = node.childNode(withName: "chain_link_\(idx)", recursively: false) {
                    let frac = Float(idx + 1) / 7.0
                    link.position = SCNVector3(0, 0, -dist * frac * invScale)
                    link.isHidden = dist < 0.45
                }
            }
        }
    }

    func releaseProjectileNode(
        _ node: SCNNode?,
        style: MOBASkillVisualStyle,
        isChainedHook: Bool = false,
        isSniperTracer: Bool = false
    ) {
        guard let node else { return }
        if isChainedHook {
            chainedHookPool.release(node)
        } else if isSniperTracer {
            sniperTracerPool.release(node)
        } else {
            switch style {
            case .bolt:
                boltPool.release(node)
            case .orb, .aoe:
                orbPool.release(node)
            case .crescent, .corridor:
                crescentPool.release(node)
            }
        }
    }

    /// Phát nổ Cột Pha Lê / Thần Trận 3D cao `2.75m` tại điểm chỉ định (tự động thu hồi về Pool sau `duration`).
    func spawnAoEEruption(
        at centerXZ: SIMD2<Float>,
        radiusMeters: Float,
        color: UIColor,
        duration: Float = 0.28
    ) {
        let node = aoeEruptionPool.acquire()
        node.position = SCNVector3(centerXZ.x, 0, centerXZ.y)
        let targetScale = max(0.5, radiusMeters)
        node.scale = SCNVector3(targetScale * 0.72, 1.0, targetScale * 0.72)
        applyTint(color, to: node)

        activeTimedEffects.append(TimedEffect(
            node: node,
            poolKind: .aoeEruption,
            elapsed: 0,
            duration: max(0.12, duration),
            startScaleXZ: targetScale * 0.72,
            endScaleXZ: targetScale * 1.04
        ))

        spawnShockwave(
            at: centerXZ,
            startRadiusMeters: radiusMeters * 0.35,
            endRadiusMeters: radiusMeters * 1.16,
            color: color,
            duration: duration
        )
    }

    /// Phát luồng kiếm khí / sóng năng lượng 3D quét dọc hành lang (`corridorSweep`).
    func spawnCorridorSlashBlast(
        originXZ: SIMD2<Float>,
        directionXZ: SIMD2<Float>,
        lengthMeters: Float,
        halfWidthMeters: Float,
        color: UIColor,
        duration: Float = 0.22
    ) {
        let node = corridorWavePool.acquire()
        node.position = SCNVector3(originXZ.x, 0.04, originXZ.y)
        node.eulerAngles.y = atan2(directionXZ.x, directionXZ.y)
        let fullW = max(0.4, halfWidthMeters * 2.0)
        node.scale = SCNVector3(fullW, 1.0, max(1.0, lengthMeters))
        applyTint(color, to: node)

        activeTimedEffects.append(TimedEffect(
            node: node,
            poolKind: .corridorWave,
            elapsed: 0,
            duration: max(0.10, duration),
            startScaleXZ: fullW,
            endScaleXZ: fullW * 1.08
        ))
    }

    func spawnShockwave(
        at centerXZ: SIMD2<Float>,
        startRadiusMeters: Float,
        endRadiusMeters: Float,
        color: UIColor,
        duration: Float = 0.24
    ) {
        let maxShockwaves = thermal.allowSecondaryEffects ? 14 : 6
        if activeTimedEffects.count >= maxShockwaves + 8 { return }

        let node = shockwavePool.acquire()
        node.position = SCNVector3(centerXZ.x, 0.05, centerXZ.y)
        let s0 = max(0.15, startRadiusMeters * 2.0)
        let s1 = max(0.30, endRadiusMeters * 2.0)
        node.scale = SCNVector3(s0, 1.0, s0)
        applyTint(color, to: node)

        activeTimedEffects.append(TimedEffect(
            node: node,
            poolKind: .shockwave,
            elapsed: 0,
            duration: max(0.08, duration),
            startScaleXZ: s0,
            endScaleXZ: s1
        ))
    }

    // MARK: - Part B: 1:1 Meter Benchmark & 16-Hero Spawner + Swept SIMD Simulation

    /// Sinh trực tiếp 1 trong 3 bài tập Benchmark cốt lõi theo chuẩn 1:1 mét:
    /// 1) Hook/Linear `20.0 m/s` (`14.5m`), 2) Delayed Circle AoE `0.60s` (`r = 2.10m`), 3) Sniper Lock `0.30s` + đạn `42.0 m/s`.
    func spawnBenchmarkArchetype(
        _ archetype: MOBABenchmarkArchetype,
        originXZ: SIMD2<Float>,
        targetXZ: SIMD2<Float>,
        speedMultiplier: Float = 1.0
    ) {
        let mult = max(0.6, min(1.6, speedMultiplier))
        let dir = CollisionMath.normalize(targetXZ - originXZ)

        switch archetype {
        case .highSpeedHookLinear:
            let color = SkillColorRGBA.hookRed.uiColor
            let range: Float = 14.5 // Chuẩn 13m - 16m
            let radius: Float = 0.55
            let tele: Float = 0.42 / (0.85 + 0.15 * mult)
            let decal = acquireLinearTelegraph(
                originXZ: originXZ,
                directionXZ: dir,
                lengthMeters: range,
                widthMeters: radius * 2.0,
                color: color,
                fillMode: .lengthSweep
            )
            activeManagedSkills.append(ManagedSkillInstance(
                heroID: "grakk_hook",
                heroName: "Grakk",
                baseScore: 30,
                countsTowardScore: true,
                color: color,
                visualStyle: .bolt,
                hitRadiusMeters: radius,
                speedMetersPerSec: 20.0 * mult,
                telegraphSeconds: tele,
                originXZ: originXZ,
                positionXZ: originXZ,
                previousXZ: originXZ,
                directionXZ: dir,
                behavior: .linear(rangeMeters: range, isChainedHook: true, isSniperTracer: false),
                linearDecal: decal
            ))

        case .delayedCircularAoE:
            let color = SkillColorRGBA.frostCyan.uiColor
            let radius: Float = 2.10 // Chuẩn 1.8m - 2.4m
            let tele: Float = 0.60 / (0.85 + 0.15 * mult) // Chuẩn 0.60s ground progress fill circle
            let decal = acquireCircleTelegraph(centerXZ: targetXZ, radiusMeters: radius, color: color)
            activeManagedSkills.append(ManagedSkillInstance(
                heroID: "dieuthuyen_freeze",
                heroName: "Điêu Thuyền",
                baseScore: 28,
                countsTowardScore: true,
                color: color,
                visualStyle: .aoe,
                hitRadiusMeters: radius,
                speedMetersPerSec: 0,
                telegraphSeconds: tele,
                originXZ: targetXZ,
                positionXZ: targetXZ,
                previousXZ: targetXZ,
                directionXZ: SIMD2<Float>(0, 1),
                behavior: .delayedCircleAoE(radiusMeters: radius),
                circleDecal: decal
            ))

        case .sniperLaserLock:
            let color = SkillColorRGBA.snipeCrimson.uiColor
            let range: Float = 22.0
            let radius: Float = 0.42
            let totalTele: Float = max(0.55, 0.85 / (0.85 + 0.15 * mult))
            let decal = acquireSniperTelegraph(
                originXZ: originXZ,
                directionXZ: dir,
                lengthMeters: range,
                color: color
            )
            activeManagedSkills.append(ManagedSkillInstance(
                heroID: "elsu_snipe",
                heroName: "Elsu",
                baseScore: 45,
                countsTowardScore: true,
                color: color,
                visualStyle: .bolt,
                hitRadiusMeters: radius,
                speedMetersPerSec: 42.0 * mult, // Chuẩn 42 m/s sniper tracer
                telegraphSeconds: totalTele,
                originXZ: originXZ,
                positionXZ: originXZ,
                previousXZ: originXZ,
                directionXZ: dir,
                behavior: .sniper(rangeMeters: range, lockWindowSeconds: 0.30, isLocked: false),
                sniperDecal: decal
            ))
        }
    }

    /// Sinh bất kỳ chiêu thức nào của toàn bộ 16 tướng Liên Quân (`HeroSkillDefinition`) ở tỉ lệ thực 1:1 mét!
    func spawnHeroSkill1to1Meters(
        _ def: HeroSkillDefinition,
        originXZ: SIMD2<Float>,
        targetXZ: SIMD2<Float>,
        playerMoveDirXZ: SIMD2<Float> = .zero,
        speedMultiplier: Float = 1.0
    ) {
        let prof = MOBASkillMeterProfile.from(hero: def, speedScale: speedMultiplier)
        let color = def.color.uiColor
        let dir = CollisionMath.normalize(targetXZ - originXZ)

        switch def.pattern {
        case .linearShot:
            let decal = acquireLinearTelegraph(
                originXZ: originXZ,
                directionXZ: dir,
                lengthMeters: prof.rangeMeters,
                widthMeters: prof.radiusMeters * 2.0,
                color: color,
                fillMode: .lengthSweep
            )
            activeManagedSkills.append(ManagedSkillInstance(
                heroID: def.id,
                heroName: def.heroName,
                baseScore: def.baseScore,
                countsTowardScore: true,
                color: color,
                visualStyle: prof.visualStyle,
                hitRadiusMeters: prof.radiusMeters,
                speedMetersPerSec: prof.speedMetersPerSec,
                telegraphSeconds: prof.telegraphSeconds,
                originXZ: originXZ,
                positionXZ: originXZ,
                previousXZ: originXZ,
                directionXZ: dir,
                behavior: .linear(
                    rangeMeters: prof.rangeMeters,
                    isChainedHook: prof.isChainedHook,
                    isSniperTracer: prof.isHighVelocityTracer
                ),
                linearDecal: decal
            ))

        case .sniperLock:
            let decal = acquireSniperTelegraph(
                originXZ: originXZ,
                directionXZ: dir,
                lengthMeters: prof.rangeMeters,
                color: color
            )
            activeManagedSkills.append(ManagedSkillInstance(
                heroID: def.id,
                heroName: def.heroName,
                baseScore: def.baseScore,
                countsTowardScore: true,
                color: color,
                visualStyle: .bolt,
                hitRadiusMeters: prof.radiusMeters,
                speedMetersPerSec: prof.speedMetersPerSec,
                telegraphSeconds: prof.telegraphSeconds,
                originXZ: originXZ,
                positionXZ: originXZ,
                previousXZ: originXZ,
                directionXZ: dir,
                behavior: .sniper(
                    rangeMeters: prof.rangeMeters,
                    lockWindowSeconds: prof.sniperLockWindowSeconds,
                    isLocked: false
                ),
                sniperDecal: decal
            ))

        case .boomerang:
            let reach = min(prof.rangeMeters, max(7.5, simd_distance(originXZ, targetXZ) + 3.2))
            let decal = acquireLinearTelegraph(
                originXZ: originXZ,
                directionXZ: dir,
                lengthMeters: reach,
                widthMeters: prof.radiusMeters * 2.0,
                color: color,
                fillMode: .lengthSweep
            )
            activeManagedSkills.append(ManagedSkillInstance(
                heroID: def.id,
                heroName: def.heroName,
                baseScore: def.baseScore,
                countsTowardScore: true,
                color: color,
                visualStyle: .crescent,
                hitRadiusMeters: prof.radiusMeters,
                speedMetersPerSec: prof.speedMetersPerSec,
                telegraphSeconds: prof.telegraphSeconds,
                originXZ: originXZ,
                positionXZ: originXZ,
                previousXZ: originXZ,
                directionXZ: dir,
                behavior: .boomerang(maxRangeMeters: reach, returning: false, turnPauseTimer: 0),
                linearDecal: decal
            ))

        case .multiFan:
            let baseAngle = atan2(dir.y, dir.x)
            let spread: Float = (def.id == "natalya_bolts") ? 0.15 : 0.26
            for (idx, delta) in [Float(-spread), 0.0, spread].enumerated() {
                let a = baseAngle + delta
                let rayDir = SIMD2<Float>(cos(a), sin(a))
                let decal = acquireLinearTelegraph(
                    originXZ: originXZ,
                    directionXZ: rayDir,
                    lengthMeters: prof.rangeMeters,
                    widthMeters: prof.radiusMeters * 1.9,
                    color: color,
                    fillMode: .lengthSweep
                )
                activeManagedSkills.append(ManagedSkillInstance(
                    heroID: def.id,
                    heroName: def.heroName,
                    baseScore: def.baseScore,
                    countsTowardScore: idx == 1,
                    color: color,
                    visualStyle: .bolt,
                    hitRadiusMeters: prof.radiusMeters,
                    speedMetersPerSec: prof.speedMetersPerSec,
                    telegraphSeconds: prof.telegraphSeconds,
                    originXZ: originXZ,
                    positionXZ: originXZ,
                    previousXZ: originXZ,
                    directionXZ: rayDir,
                    behavior: .linear(rangeMeters: prof.rangeMeters, isChainedHook: false, isSniperTracer: false),
                    linearDecal: decal
                ))
            }

        case .delayedCircle, .pulseOrb:
            let decal = acquireCircleTelegraph(centerXZ: targetXZ, radiusMeters: prof.radiusMeters, color: color)
            activeManagedSkills.append(ManagedSkillInstance(
                heroID: def.id,
                heroName: def.heroName,
                baseScore: def.baseScore,
                countsTowardScore: true,
                color: color,
                visualStyle: .aoe,
                hitRadiusMeters: prof.radiusMeters,
                speedMetersPerSec: 0,
                telegraphSeconds: prof.telegraphSeconds,
                originXZ: targetXZ,
                positionXZ: targetXZ,
                previousXZ: targetXZ,
                directionXZ: SIMD2<Float>(0, 1),
                behavior: .delayedCircleAoE(radiusMeters: prof.radiusMeters),
                circleDecal: decal
            ))

        case .mortarChain:
            let stepDir = CollisionMath.lengthSquared(playerMoveDirXZ) > 0.01
                ? CollisionMath.normalize(playerMoveDirXZ)
                : dir
            let stepSpacingMeters: Float = 2.45
            for step in 0..<3 {
                let center = targetXZ + stepDir * (Float(step) * stepSpacingMeters)
                let decal = acquireCircleTelegraph(centerXZ: center, radiusMeters: prof.radiusMeters, color: color)
                activeManagedSkills.append(ManagedSkillInstance(
                    heroID: def.id,
                    heroName: def.heroName,
                    baseScore: def.baseScore,
                    countsTowardScore: step == 2,
                    color: color,
                    visualStyle: .aoe,
                    hitRadiusMeters: prof.radiusMeters,
                    speedMetersPerSec: 0,
                    telegraphSeconds: prof.telegraphSeconds + Float(step) * 0.22,
                    originXZ: center,
                    positionXZ: center,
                    previousXZ: center,
                    directionXZ: stepDir,
                    behavior: .delayedCircleAoE(radiusMeters: prof.radiusMeters),
                    circleDecal: decal
                ))
            }

        case .explosiveOrb:
            let dist = min(prof.rangeMeters, max(4.5, simd_distance(originXZ, targetXZ)))
            let landing = originXZ + dir * dist
            let circle = acquireCircleTelegraph(centerXZ: landing, radiusMeters: prof.splashRadiusMeters, color: color)
            activeManagedSkills.append(ManagedSkillInstance(
                heroID: def.id,
                heroName: def.heroName,
                baseScore: def.baseScore,
                countsTowardScore: true,
                color: color,
                visualStyle: .orb,
                hitRadiusMeters: prof.radiusMeters,
                speedMetersPerSec: prof.speedMetersPerSec,
                telegraphSeconds: prof.telegraphSeconds,
                originXZ: originXZ,
                positionXZ: originXZ,
                previousXZ: originXZ,
                directionXZ: dir,
                behavior: .explosiveOrb(targetXZ: landing, splashRadiusMeters: prof.splashRadiusMeters),
                circleDecal: circle
            ))

        case .corridorSweep:
            let decal = acquireLinearTelegraph(
                originXZ: originXZ,
                directionXZ: dir,
                lengthMeters: prof.rangeMeters,
                widthMeters: prof.radiusMeters * 2.0,
                color: color,
                fillMode: .lateralExpand
            )
            activeManagedSkills.append(ManagedSkillInstance(
                heroID: def.id,
                heroName: def.heroName,
                baseScore: def.baseScore,
                countsTowardScore: true,
                color: color,
                visualStyle: .corridor,
                hitRadiusMeters: prof.radiusMeters,
                speedMetersPerSec: 0,
                telegraphSeconds: prof.telegraphSeconds,
                originXZ: originXZ,
                positionXZ: originXZ,
                previousXZ: originXZ,
                directionXZ: dir,
                behavior: .corridorSweep(lengthMeters: prof.rangeMeters, halfWidthMeters: prof.radiusMeters),
                linearDecal: decal
            ))

        case .twinScissorArc:
            let axis = targetXZ - originXZ
            let dist = max(5.5, min(prof.rangeMeters, sqrt(CollisionMath.lengthSquared(axis))))
            let focal = originXZ + dir * dist
            let perp = SIMD2<Float>(-dir.y, dir.x)
            let mid = (originXZ + focal) * 0.5
            let bow = min(4.2, dist * 0.44)
            let travelTime = max(0.38, (dist * 1.18) / max(10.0, prof.speedMetersPerSec))

            let focusDecal = acquireCircleTelegraph(centerXZ: focal, radiusMeters: 0.95, color: color)
            for (idx, side) in [Float(-1), Float(1)].enumerated() {
                let control = mid + perp * (bow * side)
                activeManagedSkills.append(ManagedSkillInstance(
                    heroID: def.id,
                    heroName: def.heroName,
                    baseScore: def.baseScore,
                    countsTowardScore: idx == 0,
                    color: color,
                    visualStyle: .crescent,
                    hitRadiusMeters: prof.radiusMeters,
                    speedMetersPerSec: prof.speedMetersPerSec,
                    telegraphSeconds: prof.telegraphSeconds,
                    originXZ: originXZ,
                    positionXZ: originXZ,
                    previousXZ: originXZ,
                    directionXZ: dir,
                    behavior: .twinScissorBezier(
                        p0: originXZ,
                        p1: control,
                        p2: focal,
                        travelDuration: travelTime,
                        elapsedTravel: 0
                    ),
                    circleDecal: idx == 0 ? focusDecal : nil
                ))
            }
        }
    }

    /// Cập nhật toàn bộ hiệu ứng cột nổ, sóng xung kích và các chiêu thức 1:1m đang bay.
    /// Khi truyền `playerWorldXZ`, tự động kiểm tra va chạm quét liên tục (chống xuyên đạn 42 m/s) với bán kính `0.48m`!
    @discardableResult
    func update(
        dt: Float,
        playerWorldXZ: SIMD2<Float>? = nil,
        playerHitRadiusMeters: Float = 0.48
    ) -> [MOBASkillResolutionEvent] {
        updateTimedBlastsAndShockwaves(dt: dt)
        guard !activeManagedSkills.isEmpty else { return [] }

        var events: [MOBASkillResolutionEvent] = []
        let nearMissMarginMeters: Float = 0.52

        for i in stride(from: activeManagedSkills.count - 1, through: 0, by: -1) {
            var s = activeManagedSkills[i]
            s.phaseTimer += dt
            var isFinished = false

            if s.isTelegraphing {
                let progress = min(1.0, s.phaseTimer / max(0.05, s.telegraphSeconds))
                s.linearDecal?.updateProgress(progress)
                s.circleDecal?.updateProgress(progress)

                if case .sniper(let range, let lockWindow, var locked) = s.behavior {
                    let remaining = s.telegraphSeconds - s.phaseTimer
                    if !locked && remaining > lockWindow {
                        if let pPos = playerWorldXZ {
                            let desired = CollisionMath.normalize(pPos - s.originXZ)
                            s.directionXZ = CollisionMath.normalize(s.directionXZ + (desired - s.directionXZ) * min(1.0, dt * 7.2))
                        }
                    } else if !locked {
                        locked = true
                        s.behavior = .sniper(rangeMeters: range, lockWindowSeconds: lockWindow, isLocked: true)
                        events.append(.sniperLocked(heroID: s.heroID, originXZ: s.originXZ, directionXZ: s.directionXZ))
                    }
                    s.sniperDecal?.updateAim(directionXZ: s.directionXZ, progress: progress, isLocked: locked)
                }

                if s.phaseTimer >= s.telegraphSeconds {
                    activateManagedSkill(&s, playerWorldXZ: playerWorldXZ, playerHitRadiusMeters: playerHitRadiusMeters, nearMargin: nearMissMarginMeters, events: &events, finishedImmediately: &isFinished)
                }
            } else {
                s.previousXZ = s.positionXZ

                switch s.behavior {
                case .linear(let rangeMeters, let isHook, let isTracer):
                    s.positionXZ += s.directionXZ * (s.speedMetersPerSec * dt)
                    if let node = s.projectileNode {
                        syncProjectileTransform(
                            node: node,
                            positionXZ: s.positionXZ,
                            directionXZ: s.directionXZ,
                            originXZ: s.originXZ,
                            isChainedHook: isHook
                        )
                    }
                    if let pPos = playerWorldXZ {
                        let distSq = CollisionMath.distanceSquaredPointToSegment(point: pPos, segA: s.previousXZ, segB: s.positionXZ)
                        checkPlayerDistance(&s, playerXZ: pPos, distSq: distSq, threshold: playerHitRadiusMeters + s.hitRadiusMeters, nearMargin: nearMissMarginMeters, events: &events)
                    }
                    if simd_distance(s.originXZ, s.positionXZ) >= rangeMeters || (s.hasHitPlayer && (isHook || !isTracer)) {
                        isFinished = true
                    }

                case .sniper(let rangeMeters, _, _):
                    s.positionXZ += s.directionXZ * (s.speedMetersPerSec * dt)
                    if let node = s.projectileNode {
                        syncProjectileTransform(node: node, positionXZ: s.positionXZ, directionXZ: s.directionXZ)
                    }
                    if let pPos = playerWorldXZ {
                        let distSq = CollisionMath.distanceSquaredPointToSegment(point: pPos, segA: s.previousXZ, segB: s.positionXZ)
                        checkPlayerDistance(&s, playerXZ: pPos, distSq: distSq, threshold: playerHitRadiusMeters + s.hitRadiusMeters, nearMargin: nearMissMarginMeters, events: &events)
                    }
                    if simd_distance(s.originXZ, s.positionXZ) >= rangeMeters {
                        isFinished = true
                    }

                case .boomerang(let maxRange, let returning, var pause):
                    if pause > 0 {
                        pause -= dt
                        s.behavior = .boomerang(maxRangeMeters: maxRange, returning: returning, turnPauseTimer: pause)
                    } else {
                        let moveDir = returning ? -s.directionXZ : s.directionXZ
                        s.positionXZ += moveDir * (s.speedMetersPerSec * dt)
                        if let node = s.projectileNode {
                            syncProjectileTransform(node: node, positionXZ: s.positionXZ, directionXZ: moveDir, spinBoomerangDT: dt)
                        }
                        if !returning && simd_distance(s.originXZ, s.positionXZ) >= maxRange {
                            s.behavior = .boomerang(maxRangeMeters: maxRange, returning: true, turnPauseTimer: 0.10)
                        } else if returning && simd_distance(s.originXZ, s.positionXZ) <= 0.65 {
                            isFinished = true
                        }
                    }
                    if let pPos = playerWorldXZ {
                        let distSq = CollisionMath.distanceSquaredPointToSegment(point: pPos, segA: s.previousXZ, segB: s.positionXZ)
                        checkPlayerDistance(&s, playerXZ: pPos, distSq: distSq, threshold: playerHitRadiusMeters + s.hitRadiusMeters, nearMargin: nearMissMarginMeters, events: &events)
                    }

                case .explosiveOrb(let targetXZ, let splashRadius):
                    let remainingDist = simd_distance(s.positionXZ, targetXZ)
                    let step = s.speedMetersPerSec * dt
                    if remainingDist <= step {
                        s.positionXZ = targetXZ
                        spawnAoEEruption(at: targetXZ, radiusMeters: splashRadius, color: s.color, duration: 0.28)
                        if let pPos = playerWorldXZ {
                            let distSq = CollisionMath.distanceSquared(pPos, targetXZ)
                            checkPlayerDistance(&s, playerXZ: pPos, distSq: distSq, threshold: playerHitRadiusMeters + splashRadius, nearMargin: nearMissMarginMeters, events: &events)
                        }
                        isFinished = true
                    } else {
                        s.positionXZ += s.directionXZ * step
                        if let node = s.projectileNode {
                            syncProjectileTransform(node: node, positionXZ: s.positionXZ, directionXZ: s.directionXZ)
                        }
                        if let pPos = playerWorldXZ {
                            let distSq = CollisionMath.distanceSquaredPointToSegment(point: pPos, segA: s.previousXZ, segB: s.positionXZ)
                            checkPlayerDistance(&s, playerXZ: pPos, distSq: distSq, threshold: playerHitRadiusMeters + s.hitRadiusMeters, nearMargin: nearMissMarginMeters, events: &events)
                        }
                    }

                case .twinScissorBezier(let p0, let p1, let p2, let travelDuration, var elapsed):
                    elapsed += dt
                    let t = min(1.0, elapsed / max(0.10, travelDuration))
                    s.positionXZ = CollisionMath.quadraticBezier(p0: p0, p1: p1, p2: p2, t: t)
                    let tangent = CollisionMath.normalize(CollisionMath.quadraticBezierTangent(p0: p0, p1: p1, p2: p2, t: t))
                    if let node = s.projectileNode {
                        syncProjectileTransform(node: node, positionXZ: s.positionXZ, directionXZ: tangent)
                    }
                    s.behavior = .twinScissorBezier(p0: p0, p1: p1, p2: p2, travelDuration: travelDuration, elapsedTravel: elapsed)

                    if let pPos = playerWorldXZ {
                        let distSq = CollisionMath.distanceSquaredPointToSegment(point: pPos, segA: s.previousXZ, segB: s.positionXZ)
                        checkPlayerDistance(&s, playerXZ: pPos, distSq: distSq, threshold: playerHitRadiusMeters + s.hitRadiusMeters, nearMargin: nearMissMarginMeters, events: &events)
                    }
                    if t >= 1.0 {
                        spawnShockwave(at: p2, startRadiusMeters: 0.3, endRadiusMeters: 1.15, color: s.color, duration: 0.22)
                        isFinished = true
                    }

                case .delayedCircleAoE, .corridorSweep:
                    isFinished = true
                }
            }

            if isFinished {
                releaseManagedSkillNodes(s)
                if s.countsTowardScore && !s.hasHitPlayer {
                    events.append(.skillDodged(
                        heroID: s.heroID,
                        heroName: s.heroName,
                        baseScore: s.baseScore,
                        nearMiss: s.triggeredNearMiss
                    ))
                }
                activeManagedSkills.remove(at: i)
            } else {
                activeManagedSkills[i] = s
            }
        }

        return events
    }

    func resetAll() {
        for s in activeManagedSkills {
            releaseManagedSkillNodes(s)
        }
        activeManagedSkills.removeAll(keepingCapacity: true)

        for ef in activeTimedEffects {
            releaseTimedEffect(ef)
        }
        activeTimedEffects.removeAll(keepingCapacity: true)
    }

    var activeSkillCount: Int {
        activeManagedSkills.count
    }

    // MARK: - Internal Managed Skill Transitions

    private func activateManagedSkill(
        _ s: inout ManagedSkillInstance,
        playerWorldXZ: SIMD2<Float>?,
        playerHitRadiusMeters: Float,
        nearMargin: Float,
        events: inout [MOBASkillResolutionEvent],
        finishedImmediately: inout Bool
    ) {
        s.isTelegraphing = false
        s.phaseTimer = 0
        s.previousXZ = s.positionXZ

        releaseLinearTelegraph(s.linearDecal)
        s.linearDecal = nil
        releaseSniperTelegraph(s.sniperDecal)
        s.sniperDecal = nil

        switch s.behavior {
        case .linear(_, let isHook, let isTracer):
            let node = acquireProjectileNode(
                style: s.visualStyle,
                radiusMeters: s.hitRadiusMeters,
                color: s.color,
                isChainedHook: isHook,
                isSniperTracer: isTracer
            )
            syncProjectileTransform(node: node, positionXZ: s.positionXZ, directionXZ: s.directionXZ, originXZ: s.originXZ, isChainedHook: isHook)
            s.projectileNode = node

        case .sniper:
            let node = acquireProjectileNode(
                style: .bolt,
                radiusMeters: s.hitRadiusMeters,
                color: s.color,
                isChainedHook: false,
                isSniperTracer: true
            )
            syncProjectileTransform(node: node, positionXZ: s.positionXZ, directionXZ: s.directionXZ)
            s.projectileNode = node

        case .boomerang:
            let node = acquireProjectileNode(style: .crescent, radiusMeters: s.hitRadiusMeters, color: s.color)
            syncProjectileTransform(node: node, positionXZ: s.positionXZ, directionXZ: s.directionXZ)
            s.projectileNode = node

        case .explosiveOrb:
            // Giữ lại circleDecal ở vùng đích cho đến khi quả cầu bay tới phát nổ
            let node = acquireProjectileNode(style: .orb, radiusMeters: s.hitRadiusMeters, color: s.color)
            syncProjectileTransform(node: node, positionXZ: s.positionXZ, directionXZ: s.directionXZ)
            s.projectileNode = node

        case .delayedCircleAoE(let radiusMeters):
            releaseCircleTelegraph(s.circleDecal)
            s.circleDecal = nil
            spawnAoEEruption(at: s.positionXZ, radiusMeters: radiusMeters, color: s.color, duration: 0.30)
            if let pPos = playerWorldXZ {
                let distSq = CollisionMath.distanceSquared(pPos, s.positionXZ)
                checkPlayerDistance(&s, playerXZ: pPos, distSq: distSq, threshold: playerHitRadiusMeters + radiusMeters, nearMargin: nearMargin, events: &events)
            }
            finishedImmediately = true

        case .corridorSweep(let lengthMeters, let halfWidthMeters):
            spawnCorridorSlashBlast(
                originXZ: s.originXZ,
                directionXZ: s.directionXZ,
                lengthMeters: lengthMeters,
                halfWidthMeters: halfWidthMeters,
                color: s.color,
                duration: 0.22
            )
            if let pPos = playerWorldXZ {
                let hit = CollisionMath.circleIntersectsOrientedCorridor(
                    center: pPos,
                    radius: playerHitRadiusMeters,
                    origin: s.originXZ,
                    unitDir: s.directionXZ,
                    length: lengthMeters,
                    halfWidth: halfWidthMeters
                )
                if hit {
                    s.hasHitPlayer = true
                    events.append(.playerHit(heroID: s.heroID, heroName: s.heroName, impactXZ: pPos, color: s.color))
                } else {
                    let near = CollisionMath.circleIntersectsOrientedCorridor(
                        center: pPos,
                        radius: playerHitRadiusMeters + nearMargin,
                        origin: s.originXZ,
                        unitDir: s.directionXZ,
                        length: lengthMeters,
                        halfWidth: halfWidthMeters
                    )
                    if near { s.triggeredNearMiss = true }
                }
            }
            finishedImmediately = true

        case .twinScissorBezier:
            releaseCircleTelegraph(s.circleDecal)
            s.circleDecal = nil
            let node = acquireProjectileNode(style: .crescent, radiusMeters: s.hitRadiusMeters, color: s.color)
            syncProjectileTransform(node: node, positionXZ: s.positionXZ, directionXZ: s.directionXZ)
            s.projectileNode = node
        }
    }

    private func checkPlayerDistance(
        _ s: inout ManagedSkillInstance,
        playerXZ: SIMD2<Float>,
        distSq: Float,
        threshold: Float,
        nearMargin: Float,
        events: inout [MOBASkillResolutionEvent]
    ) {
        guard !s.hasHitPlayer else { return }
        if distSq <= threshold * threshold {
            s.hasHitPlayer = true
            events.append(.playerHit(heroID: s.heroID, heroName: s.heroName, impactXZ: playerXZ, color: s.color))
        } else {
            let nearR = threshold + nearMargin
            if distSq <= nearR * nearR {
                s.triggeredNearMiss = true
            }
        }
    }

    private func releaseManagedSkillNodes(_ s: ManagedSkillInstance) {
        releaseLinearTelegraph(s.linearDecal)
        releaseCircleTelegraph(s.circleDecal)
        releaseSniperTelegraph(s.sniperDecal)

        switch s.behavior {
        case .linear(_, let isHook, let isTracer):
            releaseProjectileNode(s.projectileNode, style: s.visualStyle, isChainedHook: isHook, isSniperTracer: isTracer)
        case .sniper:
            releaseProjectileNode(s.projectileNode, style: .bolt, isChainedHook: false, isSniperTracer: true)
        default:
            releaseProjectileNode(s.projectileNode, style: s.visualStyle)
        }
    }

    private func updateTimedBlastsAndShockwaves(dt: Float) {
        for i in stride(from: activeTimedEffects.count - 1, through: 0, by: -1) {
            var ef = activeTimedEffects[i]
            ef.elapsed += dt
            let t = min(1.0, ef.elapsed / ef.duration)
            let sc = ef.startScaleXZ + (ef.endScaleXZ - ef.startScaleXZ) * t

            switch ef.poolKind {
            case .aoeEruption:
                let popY: Float = t < 0.25 ? (t / 0.25) * 1.12 : max(0.65, 1.12 - (t - 0.25) * 0.45)
                ef.node.scale = SCNVector3(sc, popY, sc)
                ef.node.opacity = CGFloat(1.0 - pow(t, 1.6))
            case .corridorWave:
                ef.node.scale.x = sc
                ef.node.opacity = CGFloat(1.0 - t)
            case .shockwave:
                ef.node.scale = SCNVector3(sc, 1.0, sc)
                ef.node.opacity = CGFloat(1.0 - t)
            }

            if ef.elapsed >= ef.duration {
                releaseTimedEffect(ef)
                activeTimedEffects.remove(at: i)
            } else {
                activeTimedEffects[i] = ef
            }
        }
    }

    private func releaseTimedEffect(_ ef: TimedEffect) {
        switch ef.poolKind {
        case .aoeEruption: aoeEruptionPool.release(ef.node)
        case .corridorWave: corridorWavePool.release(ef.node)
        case .shockwave: shockwavePool.release(ef.node)
        }
    }

    private func applyTint(_ color: UIColor, to root: SCNNode) {
        for child in root.childNodes where child.name == "tint" {
            child.geometry?.firstMaterial?.diffuse.contents = color
        }
        if root.name == "tint" {
            root.geometry?.firstMaterial?.diffuse.contents = color
        }
    }

    // MARK: - 1:1 Meter 3D Mesh Builders (Local +Z Forward)

    private static func buildBoltProjectileNode() -> SCNNode {
        let holder = SCNNode()

        let tintMat = SCNMaterial()
        tintMat.lightingModel = .constant
        tintMat.diffuse.contents = UIColor.white
        tintMat.blendMode = .add

        let coreMat = SCNMaterial()
        coreMat.lightingModel = .constant
        coreMat.diffuse.contents = UIColor.white

        // Đầu mũi giáo / tên thần dài 0.85m hướng +Z
        let spearHead = SCNCone(topRadius: 0.0, bottomRadius: 0.23, height: 0.84)
        spearHead.radialSegmentCount = 8
        spearHead.materials = [tintMat]
        let headNode = SCNNode(geometry: spearHead)
        headNode.name = "tint"
        headNode.eulerAngles.x = .pi * 0.5
        headNode.position = SCNVector3(0, 0, 0.34)
        headNode.castsShadow = false
        holder.addChildNode(headNode)

        let shaft = SCNCylinder(radius: 0.095, height: 1.05)
        shaft.radialSegmentCount = 8
        shaft.materials = [coreMat]
        let shaftNode = SCNNode(geometry: shaft)
        shaftNode.eulerAngles.x = .pi * 0.5
        shaftNode.position = SCNVector3(0, 0, -0.26)
        shaftNode.castsShadow = false
        holder.addChildNode(shaftNode)

        let fin = SCNBox(width: 0.56, height: 0.05, length: 0.48, chamferRadius: 0.02)
        fin.materials = [tintMat]
        let finNode = SCNNode(geometry: fin)
        finNode.name = "tint"
        finNode.position = SCNVector3(0, 0, -0.44)
        finNode.castsShadow = false
        holder.addChildNode(finNode)

        return holder
    }

    private static func buildChainedHookProjectileNode() -> SCNNode {
        let holder = SCNNode()

        let hookMat = SCNMaterial()
        hookMat.lightingModel = .constant
        hookMat.diffuse.contents = UIColor.white

        let goldChainMat = SCNMaterial()
        goldChainMat.lightingModel = .constant
        goldChainMat.diffuse.contents = UIColor(red: 0.96, green: 0.78, blue: 0.36, alpha: 0.92)

        // Lưỡi móc sắt chữ C khổng lồ kèm ngạnh nhọn phía trước (+Z)
        let clawRing = SCNTorus(ringRadius: 0.34, pipeRadius: 0.085)
        clawRing.ringSegmentCount = 14
        clawRing.pipeSegmentCount = 8
        clawRing.materials = [hookMat]
        let clawNode = SCNNode(geometry: clawRing)
        clawNode.name = "tint"
        clawNode.castsShadow = false
        holder.addChildNode(clawNode)

        let spike = SCNCone(topRadius: 0.0, bottomRadius: 0.19, height: 0.62)
        spike.radialSegmentCount = 6
        spike.materials = [hookMat]
        let spikeNode = SCNNode(geometry: spike)
        spikeNode.name = "tint"
        spikeNode.eulerAngles.x = .pi * 0.5
        spikeNode.position = SCNVector3(0, 0, 0.38)
        spikeNode.castsShadow = false
        holder.addChildNode(spikeNode)

        // 6 mắt xích 3D nối dài phía sau (-Z) được co giãn động từ tay Grakk tới đầu móc!
        let linkGeo = SCNTorus(ringRadius: 0.14, pipeRadius: 0.038)
        linkGeo.ringSegmentCount = 10
        linkGeo.pipeSegmentCount = 6
        linkGeo.materials = [goldChainMat]

        for idx in 0..<6 {
            let linkNode = SCNNode(geometry: linkGeo)
            linkNode.name = "chain_link_\(idx)"
            linkNode.eulerAngles.z = (idx % 2 == 0) ? 0 : (.pi * 0.5)
            linkNode.castsShadow = false
            holder.addChildNode(linkNode)
        }

        return holder
    }

    private static func buildSniperTracerNode() -> SCNNode {
        let holder = SCNNode()

        let coreMat = SCNMaterial()
        coreMat.lightingModel = .constant
        coreMat.diffuse.contents = UIColor.white

        let machMat = SCNMaterial()
        machMat.lightingModel = .constant
        machMat.diffuse.contents = UIColor.white
        machMat.writesToDepthBuffer = false
        machMat.blendMode = .add

        // Lõi đạn trắng nóng kéo vệt dài 2.35m ở vận tốc 42 m/s
        let coreCyl = SCNCylinder(radius: 0.065, height: 2.35)
        coreCyl.radialSegmentCount = 8
        coreCyl.materials = [coreMat]
        let coreNode = SCNNode(geometry: coreCyl)
        coreNode.eulerAngles.x = .pi * 0.5
        coreNode.position = SCNVector3(0, 0, -0.75)
        coreNode.castsShadow = false
        holder.addChildNode(coreNode)

        // Nón xung kích siêu thanh đỏ thẫm bao quanh đầu đạn
        let machCone = SCNCone(topRadius: 0.0, bottomRadius: 0.28, height: 1.95)
        machCone.radialSegmentCount = 10
        machCone.materials = [machMat]
        let machNode = SCNNode(geometry: machCone)
        machNode.name = "tint"
        machNode.eulerAngles.x = .pi * 0.5
        machNode.position = SCNVector3(0, 0, -0.45)
        machNode.castsShadow = false
        holder.addChildNode(machNode)

        return holder
    }

    private static func buildOrbProjectileNode() -> SCNNode {
        let holder = SCNNode()

        let core = SCNSphere(radius: 0.28)
        core.segmentCount = 12
        let coreMat = SCNMaterial()
        coreMat.lightingModel = .constant
        coreMat.diffuse.contents = UIColor.white
        core.materials = [coreMat]
        let coreNode = SCNNode(geometry: core)
        coreNode.castsShadow = false
        holder.addChildNode(coreNode)

        let shell = SCNSphere(radius: 0.52)
        shell.segmentCount = 14
        let shellMat = SCNMaterial()
        shellMat.lightingModel = .constant
        shellMat.diffuse.contents = UIColor.white
        shellMat.writesToDepthBuffer = false
        shellMat.blendMode = .add
        shell.materials = [shellMat]
        let shellNode = SCNNode(geometry: shell)
        shellNode.name = "tint"
        shellNode.castsShadow = false
        holder.addChildNode(shellNode)

        // Đuôi sao chổi kéo phía sau (-Z)
        let tail = SCNCone(topRadius: 0.34, bottomRadius: 0.0, height: 1.05)
        tail.radialSegmentCount = 10
        tail.materials = [shellMat]
        let tailNode = SCNNode(geometry: tail)
        tailNode.name = "tint"
        tailNode.eulerAngles.x = .pi * 0.5
        tailNode.position = SCNVector3(0, 0, -0.64)
        tailNode.castsShadow = false
        holder.addChildNode(tailNode)

        return holder
    }

    private static func buildCrescentProjectileNode() -> SCNNode {
        let holder = SCNNode()

        let bladeMat = SCNMaterial()
        bladeMat.lightingModel = .constant
        bladeMat.diffuse.contents = UIColor.white
        bladeMat.writesToDepthBuffer = false
        bladeMat.blendMode = .add

        let torus = SCNTorus(ringRadius: 0.48, pipeRadius: 0.095)
        torus.ringSegmentCount = 16
        torus.pipeSegmentCount = 8
        torus.materials = [bladeMat]
        let arcNode = SCNNode(geometry: torus)
        arcNode.name = "tint"
        arcNode.scale = SCNVector3(1.22, 0.45, 1.32)
        arcNode.castsShadow = false
        holder.addChildNode(arcNode)

        let edgeMat = SCNMaterial()
        edgeMat.lightingModel = .constant
        edgeMat.diffuse.contents = UIColor.white
        let wing = SCNBox(width: 0.78, height: 0.06, length: 0.32, chamferRadius: 0.03)
        wing.materials = [edgeMat]
        let wingNode = SCNNode(geometry: wing)
        wingNode.position = SCNVector3(0, 0, 0.14)
        wingNode.castsShadow = false
        holder.addChildNode(wingNode)

        return holder
    }

    private static func buildCorridorSlashNode() -> SCNNode {
        // Sóng kiếm khí quét dọc +Z từ gốc (0, 0, 0) đến z = +1.0m (được scale theo width x length thực tế)
        let holder = SCNNode()
        let mat = SCNMaterial()
        mat.lightingModel = .constant
        mat.diffuse.contents = UIColor.white
        mat.writesToDepthBuffer = false
        mat.blendMode = .add

        let waveBox = SCNBox(width: 0.96, height: 1.15, length: 1.0, chamferRadius: 0.08)
        waveBox.materials = [mat]
        let waveNode = SCNNode(geometry: waveBox)
        waveNode.name = "tint"
        waveNode.position = SCNVector3(0, 0.58, 0.5)
        waveNode.castsShadow = false
        holder.addChildNode(waveNode)
        return holder
    }

    private static func buildCrystalPillarEruptionNode() -> SCNNode {
        // Tổ hợp Cột Năng Lượng + 6 gai băng/pha lê 3D trồi từ mặt đất (chuẩn bán kính gốc 1.0m, cao 2.75m)
        let holder = SCNNode()

        let pillarMat = SCNMaterial()
        pillarMat.lightingModel = .constant
        pillarMat.diffuse.contents = UIColor.white
        pillarMat.writesToDepthBuffer = false
        pillarMat.blendMode = .add

        let mainColumn = SCNCylinder(radius: 0.88, height: 2.65)
        mainColumn.radialSegmentCount = 16
        mainColumn.materials = [pillarMat]
        let colNode = SCNNode(geometry: mainColumn)
        colNode.name = "tint"
        colNode.position = SCNVector3(0, 1.325, 0)
        colNode.castsShadow = false
        holder.addChildNode(colNode)

        let coreMat = SCNMaterial()
        coreMat.lightingModel = .constant
        coreMat.diffuse.contents = UIColor.white.withAlphaComponent(0.82)
        coreMat.writesToDepthBuffer = false
        coreMat.blendMode = .add

        let centerSpike = SCNCone(topRadius: 0.0, bottomRadius: 0.42, height: 2.85)
        centerSpike.radialSegmentCount = 6
        centerSpike.materials = [coreMat]
        let centerNode = SCNNode(geometry: centerSpike)
        centerNode.position = SCNVector3(0, 1.425, 0)
        centerNode.castsShadow = false
        holder.addChildNode(centerNode)

        let outerShard = SCNCone(topRadius: 0.0, bottomRadius: 0.22, height: 1.45)
        outerShard.radialSegmentCount = 5
        outerShard.materials = [pillarMat]
        for i in 0..<6 {
            let a = Float(i) * (.pi / 3.0)
            let sNode = SCNNode(geometry: outerShard)
            sNode.name = "tint"
            sNode.position = SCNVector3(cos(a) * 0.72, 0.68, sin(a) * 0.72)
            sNode.eulerAngles = SCNVector3(sin(a) * 0.26, a, -cos(a) * 0.26)
            sNode.castsShadow = false
            holder.addChildNode(sNode)
        }

        return holder
    }

    private static func buildShockwaveTorusNode() -> SCNNode {
        let torus = SCNTorus(ringRadius: 0.5, pipeRadius: 0.048)
        torus.ringSegmentCount = 20
        torus.pipeSegmentCount = 6
        let mat = SCNMaterial()
        mat.lightingModel = .constant
        mat.diffuse.contents = UIColor.white
        mat.writesToDepthBuffer = false
        mat.blendMode = .add
        torus.materials = [mat]
        let node = SCNNode(geometry: torus)
        node.name = "tint"
        node.castsShadow = false
        return node
    }

    // MARK: - Sharp High-Contrast Ground Telegraph Textures (Cached Once)

    private static func makeSharpLinearBorderTexture() -> UIImage {
        // Trên plane xoay eulerAngles.x = -π/2 đặt tại z = +0.5:
        // Đỉnh ảnh (y = 0) nằm tại z = 0 (gốc bắn), đáy ảnh (y = 256) nằm tại z = +1.0 (mũi nhọn tầm xa).
        let size = CGSize(width: 128, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext

            // Nền cảnh báo mờ dịu bên trong vạch
            cg.setFillColor(UIColor.white.withAlphaComponent(0.14).cgColor)
            cg.fill(CGRect(x: 6, y: 4, width: 116, height: 232))

            // Hai viền dọc sắc nét hai bên hành lang
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.96).cgColor)
            cg.setLineWidth(6.0)
            cg.move(to: CGPoint(x: 5, y: 4))
            cg.addLine(to: CGPoint(x: 5, y: 234))
            cg.move(to: CGPoint(x: 123, y: 4))
            cg.addLine(to: CGPoint(x: 123, y: 234))
            cg.strokePath()

            // Mũi tên giới hạn tầm chiêu sắc lẹm ở đầu +Z (y -> 252)
            let cap = UIBezierPath()
            cap.move(to: CGPoint(x: 5, y: 230))
            cap.addLine(to: CGPoint(x: 64, y: 252))
            cap.addLine(to: CGPoint(x: 123, y: 230))
            cg.setLineWidth(6.5)
            cg.addPath(cap.cgPath)
            cg.strokePath()

            // Vạch chevron định hướng bên trong thân hành lang
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.36).cgColor)
            cg.setLineWidth(3.0)
            for cy in [CGFloat(76), CGFloat(140), CGFloat(198)] {
                let chev = UIBezierPath()
                chev.move(to: CGPoint(x: 30, y: cy - 14))
                chev.addLine(to: CGPoint(x: 64, y: cy + 6))
                chev.addLine(to: CGPoint(x: 98, y: cy - 14))
                cg.addPath(chev.cgPath)
                cg.strokePath()
            }
        }
    }

    private static func makeLinearChargeFillTexture() -> UIImage {
        let size = CGSize(width: 64, height: 128)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let colors = [
                UIColor.white.withAlphaComponent(0.24).cgColor,
                UIColor.white.withAlphaComponent(0.58).cgColor,
                UIColor.white.withAlphaComponent(0.96).cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.84, 1.0]) {
                cg.drawLinearGradient(
                    grad,
                    start: CGPoint(x: 32, y: 0),
                    end: CGPoint(x: 32, y: 128),
                    options: []
                )
            }
            // Vạch đầu sóng năng lượng rực sáng tại mép tiến trình hiện tại
            cg.setFillColor(UIColor.white.cgColor)
            cg.fill(CGRect(x: 0, y: 121, width: 64, height: 7))
        }
    }

    private static func makeSharpCircleBorderTexture() -> UIImage {
        let size = CGSize(width: 256, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let center = CGPoint(x: 128, y: 128)

            let bgColors = [
                UIColor.white.withAlphaComponent(0.06).cgColor,
                UIColor.white.withAlphaComponent(0.16).cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors, locations: [0.0, 1.0]) {
                cg.drawRadialGradient(grad, startCenter: center, startRadius: 4, endCenter: center, endRadius: 120, options: [])
            }

            // Vành tròn ranh giới sát thương cực sắc nét
            cg.setStrokeColor(UIColor.white.cgColor)
            cg.setLineWidth(7.5)
            cg.strokeEllipse(in: CGRect(x: 8, y: 8, width: 240, height: 240))

            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.45).cgColor)
            cg.setLineWidth(2.2)
            cg.setLineDash(phase: 0, lengths: [14, 10])
            cg.strokeEllipse(in: CGRect(x: 22, y: 22, width: 212, height: 212))
        }
    }

    private static func makeRadialProgressFillTexture() -> UIImage {
        let size = CGSize(width: 256, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let c = CGPoint(x: 128, y: 128)
            let colors = [
                UIColor.white.withAlphaComponent(0.20).cgColor,
                UIColor.white.withAlphaComponent(0.50).cgColor,
                UIColor.white.withAlphaComponent(0.92).cgColor
            ] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.80, 1.0]) {
                cg.drawRadialGradient(g, startCenter: c, startRadius: 4, endCenter: c, endRadius: 120, options: [])
            }
            cg.setStrokeColor(UIColor.white.cgColor)
            cg.setLineWidth(4.5)
            cg.strokeEllipse(in: CGRect(x: 8, y: 8, width: 240, height: 240))
        }
    }

    private static func makeRuneSweepReticleTexture() -> UIImage {
        let size = CGSize(width: 256, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let c = CGPoint(x: 128, y: 128)

            // Cung quét đồng hồ báo nhịp nổ AoE
            let arc1 = UIBezierPath(arcCenter: c, radius: 108, startAngle: 0, endAngle: .pi * 0.65, clockwise: true)
            let arc2 = UIBezierPath(arcCenter: c, radius: 108, startAngle: .pi, endAngle: .pi * 1.65, clockwise: true)
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.82).cgColor)
            cg.setLineWidth(5.0)
            cg.addPath(arc1.cgPath)
            cg.addPath(arc2.cgPath)
            cg.strokePath()

            // Tâm chữ thập nhỏ chính giữa vòng AoE
            cg.setLineWidth(2.5)
            cg.move(to: CGPoint(x: 112, y: 128))
            cg.addLine(to: CGPoint(x: 144, y: 128))
            cg.move(to: CGPoint(x: 128, y: 112))
            cg.addLine(to: CGPoint(x: 128, y: 144))
            cg.strokePath()
        }
    }

    private static func makeSniperLaserTexture() -> UIImage {
        let size = CGSize(width: 64, height: 64)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let colors = [
                UIColor.clear.cgColor,
                UIColor.white.withAlphaComponent(0.55).cgColor,
                UIColor.white.cgColor,
                UIColor.white.withAlphaComponent(0.55).cgColor,
                UIColor.clear.cgColor
            ] as CFArray
            if let grad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0.0, 0.32, 0.50, 0.68, 1.0]
            ) {
                cg.drawLinearGradient(
                    grad,
                    start: CGPoint(x: 0, y: 32),
                    end: CGPoint(x: 64, y: 32),
                    options: []
                )
            }
        }
    }
}
