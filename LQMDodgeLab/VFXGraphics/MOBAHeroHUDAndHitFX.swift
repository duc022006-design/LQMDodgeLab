import SceneKit
import UIKit
import simd

/// Kiểu màu chữ nổi Billboard 3D khi trúng đòn, né sát nút hoặc bật miễn thương.
enum MOBAFloatingTextStyle: Hashable {
    case damageCrimson
    case nearMissGold
    case dodgeCyan
    case immuneAzure
}

/// Tổ hợp Vòng Định Vị Chân (`radius ~ 0.56m`, `y = 0.02m` + Mũi tên Chevron chỉ hướng mặt `+Z`),
/// Vòng Hitbox (`0.48m`), Vòm Khiên Băng Sương và Thanh Máu Billboard (`y = 2.15m`) gắn theo tướng `1.80m`.
final class MOBAHeroHUDRig {
    static let standardHeroHeight: Float = 1.80
    static let overheadBarHeight: Float = 2.15
    static let footRingRadius: Float = 0.56
    static let defaultHitboxRadius: Float = 0.48

    /// Node gốc của HUD (đặt tại `(worldX, 0, worldZ)`, KHÔNG xoay nghiêng theo animation thân tướng để Billboard ổn định 100%).
    let rootNode: SCNNode
    /// Vòng định vị chân `radius = 0.56m` tại `y = 0.020m` kèm mũi tên Chevron sáng chỉ hướng mặt (`eulerAngles.y`).
    let footPositioningNode: SCNNode
    /// Vòng tròn Hitbox vật lý chuẩn `radius = 0.48m` tại `y = 0.018m` (có thể bật/tắt trong Cài đặt).
    let hitboxRingNode: SCNNode
    /// Vòm năng lượng Băng Sương / Miễn Thương bao quanh tướng `1.80m`.
    let shieldDomeNode: SCNNode
    /// Node Billboard Thanh Máu + Avatar treo ở `y = 2.15m` phía trên đầu tướng `1.80m`.
    let overheadBarNode: SCNNode
    let overheadBarPlane: SCNPlane

    private var lastRenderedHPKey: String = ""

    fileprivate init(
        isEnemy: Bool,
        accentColor: UIColor,
        hitboxRadius: Float,
        footRingTexture: UIImage,
        hitboxTexture: UIImage,
        contactShadowTexture: UIImage
    ) {
        rootNode = SCNNode()
        rootNode.name = isEnemy ? "moba_enemy_hud_rig" : "moba_player_hud_rig"

        // 1. Contact Blob Shadow dưới chân (y = 0.012m — giữ chân tướng bám sàn đá ngay cả khi tắt bóng đổ thời gian thực)
        let shadowPlane = SCNPlane(width: 1.04, height: 1.04)
        let shadowMat = SCNMaterial()
        shadowMat.lightingModel = .constant
        shadowMat.diffuse.contents = contactShadowTexture
        shadowMat.writesToDepthBuffer = false
        shadowMat.blendMode = .alpha
        shadowPlane.materials = [shadowMat]

        let shadowNode = SCNNode(geometry: shadowPlane)
        shadowNode.name = "moba_hud_ignore_flash"
        shadowNode.eulerAngles.x = -.pi * 0.5
        shadowNode.position = SCNVector3(0, 0.012, 0)
        shadowNode.castsShadow = false
        rootNode.addChildNode(shadowNode)

        // 2. Vòng tròn Hitbox trụ 0.48m tinh tế (y = 0.018m)
        let hitDiameter = CGFloat(max(0.2, hitboxRadius * 2.0))
        let hitPlane = SCNPlane(width: hitDiameter, height: hitDiameter)
        let hitMat = SCNMaterial()
        hitMat.lightingModel = .constant
        hitMat.diffuse.contents = hitboxTexture
        hitMat.multiply.contents = isEnemy
            ? UIColor(red: 1.00, green: 0.28, blue: 0.32, alpha: 0.62)
            : UIColor(red: 0.28, green: 0.96, blue: 1.00, alpha: 0.58)
        hitMat.writesToDepthBuffer = false
        hitMat.blendMode = .add
        hitPlane.materials = [hitMat]

        hitboxRingNode = SCNNode(geometry: hitPlane)
        hitboxRingNode.name = "moba_hud_ignore_flash"
        hitboxRingNode.eulerAngles.x = -.pi * 0.5
        hitboxRingNode.position = SCNVector3(0, 0.018, 0)
        hitboxRingNode.castsShadow = false
        rootNode.addChildNode(hitboxRingNode)

        // 3. Vòng Định Vị Chân MOBA (`radius = 0.56m`, `y = 0.020m`) + Mũi tên Chevron sáng chỉ hướng mặt (+Z cục bộ)
        footPositioningNode = SCNNode()
        footPositioningNode.name = "moba_hud_ignore_flash"
        footPositioningNode.position = SCNVector3(0, 0.020, 0)
        rootNode.addChildNode(footPositioningNode)

        let ringDiameter = CGFloat(Self.footRingRadius * 2.0) // 1.12m
        let footPlane = SCNPlane(width: ringDiameter, height: ringDiameter)
        let footMat = SCNMaterial()
        footMat.lightingModel = .constant
        footMat.diffuse.contents = footRingTexture
        footMat.multiply.contents = isEnemy
            ? UIColor(red: 1.00, green: 0.26, blue: 0.30, alpha: 0.88)
            : accentColor.withAlphaComponent(0.92)
        footMat.writesToDepthBuffer = false
        footMat.blendMode = .add
        footPlane.materials = [footMat]

        let footDiscNode = SCNNode(geometry: footPlane)
        footDiscNode.name = "moba_hud_ignore_flash"
        footDiscNode.eulerAngles.x = -.pi * 0.5
        footDiscNode.castsShadow = false
        footPositioningNode.addChildNode(footDiscNode)

        // Mũi tên Chevron 3D đặt trực tiếp trên trục +Z cục bộ (`z = +0.63m .. +0.73m`) để chỉ chính xác 100% hướng mặt tướng
        let chevronColor = isEnemy
            ? UIColor(red: 1.00, green: 0.42, blue: 0.42, alpha: 1.0)
            : UIColor(red: 0.72, green: 0.98, blue: 1.00, alpha: 1.0)
        let chevronMat = SCNMaterial()
        chevronMat.lightingModel = .constant
        chevronMat.diffuse.contents = chevronColor
        chevronMat.writesToDepthBuffer = false
        chevronMat.blendMode = .add

        let wingGeo = SCNBox(width: 0.046, height: 0.010, length: 0.22, chamferRadius: 0.012)
        wingGeo.materials = [chevronMat]

        let leftWing = SCNNode(geometry: wingGeo)
        leftWing.name = "moba_hud_ignore_flash"
        leftWing.position = SCNVector3(-0.064, 0.004, 0.63)
        leftWing.eulerAngles.y = 0.62 // Hội tụ mũi nhọn tại (x = 0, z = +0.72)
        leftWing.castsShadow = false
        footPositioningNode.addChildNode(leftWing)

        let rightWing = SCNNode(geometry: wingGeo)
        rightWing.name = "moba_hud_ignore_flash"
        rightWing.position = SCNVector3(0.064, 0.004, 0.63)
        rightWing.eulerAngles.y = -0.62
        rightWing.castsShadow = false
        footPositioningNode.addChildNode(rightWing)

        let apexTipGeo = SCNCone(topRadius: 0.0, bottomRadius: 0.055, height: 0.11)
        apexTipGeo.radialSegmentCount = 4
        apexTipGeo.materials = [chevronMat]
        let apexTip = SCNNode(geometry: apexTipGeo)
        apexTip.name = "moba_hud_ignore_flash"
        apexTip.eulerAngles.x = .pi * 0.5
        apexTip.position = SCNVector3(0, 0.005, 0.74)
        apexTip.castsShadow = false
        footPositioningNode.addChildNode(apexTip)

        // 4. Vòm Khiên Băng Sương / Miễn Thương bao trọn nhân vật cao 1.80m
        let domeGeo = SCNSphere(radius: 0.96)
        domeGeo.isGeodesic = true
        domeGeo.segmentCount = 16
        let domeMat = SCNMaterial()
        domeMat.lightingModel = .constant
        domeMat.diffuse.contents = UIColor(red: 1.00, green: 0.86, blue: 0.32, alpha: 0.30)
        domeMat.emission.contents = UIColor(red: 0.35, green: 0.92, blue: 1.00, alpha: 0.22)
        domeMat.writesToDepthBuffer = false
        domeMat.blendMode = .add
        domeGeo.materials = [domeMat]

        shieldDomeNode = SCNNode(geometry: domeGeo)
        shieldDomeNode.name = "moba_hud_ignore_flash"
        shieldDomeNode.position = SCNVector3(0, 0.92, 0)
        shieldDomeNode.isHidden = true
        shieldDomeNode.castsShadow = false
        rootNode.addChildNode(shieldDomeNode)

        // 5. Thanh máu Billboard treo ở `y = 2.15m` phía trên tướng `1.80m` (tích hợp HeroAvatarRenderer)
        let planeW: CGFloat = isEnemy ? 1.62 : 1.86
        let planeH: CGFloat = isEnemy ? 0.46 : 0.53
        overheadBarPlane = SCNPlane(width: planeW, height: planeH)

        let barMat = SCNMaterial()
        barMat.lightingModel = .constant
        barMat.writesToDepthBuffer = false
        barMat.readsFromDepthBuffer = false
        overheadBarPlane.materials = [barMat]

        overheadBarNode = SCNNode(geometry: overheadBarPlane)
        overheadBarNode.name = "moba_hud_ignore_flash"
        overheadBarNode.position = SCNVector3(0, isEnemy ? 2.10 : Self.overheadBarHeight, 0)

        let billboard = SCNBillboardConstraint()
        billboard.freeAxes = .all
        overheadBarNode.constraints = [billboard]
        overheadBarNode.renderingOrder = 220
        overheadBarNode.castsShadow = false
        rootNode.addChildNode(overheadBarNode)
    }

    /// Cập nhật vị trí mặt đất `(worldX, 0, worldZ)` và góc quay mũi tên hướng mặt tướng (`facingYaw = atan2(dir.x, dir.y)`).
    @inline(__always)
    func syncPose(worldXZ: SIMD2<Float>, facingYaw: Float) {
        rootNode.position = SCNVector3(worldXZ.x, 0, worldXZ.y)
        footPositioningNode.eulerAngles.y = facingYaw
    }

    /// Dùng khi `rootNode` được gắn làm con trực tiếp của một container đã di chuyển theo `(worldX, 0, worldZ)`.
    @inline(__always)
    func syncFacingOnly(facingYaw: Float) {
        footPositioningNode.eulerAngles.y = facingYaw
    }

    func setHitboxRingVisible(_ visible: Bool) {
        hitboxRingNode.isHidden = !visible
    }

    func setShieldDomeActive(_ active: Bool, dt: Float = 0) {
        shieldDomeNode.isHidden = !active
        if active && dt > 0 {
            shieldDomeNode.eulerAngles.y += dt * 2.4
        }
    }

    /// Cập nhật Thanh Máu + Chân Dung tướng người chơi theo số mạng/ô máu nguyên (tái sử dụng cache RAM của `HeroAvatarRenderer`).
    func updatePlayerHealth(hero: PlayableHeroDefinition, hp: Int, maxHP: Int, infiniteHP: Bool) {
        let clampedMax = max(1, maxHP)
        let clampedHP = max(0, min(clampedMax, hp))
        let key = "seg_\(hero.id)_\(clampedHP)_\(clampedMax)_\(infiniteHP ? 1 : 0)"
        guard key != lastRenderedHPKey else { return }
        lastRenderedHPKey = key

        if clampedMax <= 6 {
            let img = HeroAvatarRenderer.shared.playerOverheadBar(
                hero: hero,
                hp: clampedHP,
                maxHP: clampedMax,
                infiniteHP: infiniteHP
            )
            overheadBarPlane.firstMaterial?.diffuse.contents = img
        } else {
            // Với máu thang điểm MOBA (ví dụ 1000/1000 HP, trừ -350 HP mỗi đòn), lượng hóa ra 20 nấc mượt mà
            let bucket = Int(round((Float(clampedHP) / Float(clampedMax)) * 20.0))
            let img = MOBAHeroHUDAndHitFX.renderSegmentedMOBAHealthBar(
                hero: hero,
                filledSubSteps20: bucket,
                infiniteHP: infiniteHP
            )
            overheadBarPlane.firstMaterial?.diffuse.contents = img
        }
    }

    /// Cập nhật Thanh Máu tướng địch tung chiêu (tích hợp `HeroAvatarRenderer.shared.enemyCasterTag`).
    func applyEnemyCasterHeader(enemy: HeroSkillDefinition) {
        let key = "enemy_\(enemy.id)"
        guard key != lastRenderedHPKey else { return }
        lastRenderedHPKey = key
        overheadBarPlane.firstMaterial?.diffuse.contents = HeroAvatarRenderer.shared.enemyCasterTag(enemy: enemy)
    }
}

/// Quản lý HUD dưới chân / trên đầu Tướng 3D và Hệ thống Hit Feedback chuẩn Liên Quân Mobile:
/// - Chớp đỏ vật liệu `0.12s` không rò rỉ `SCNMaterial`,
/// - Callback rung vi mô Camera `0.10s`,
/// - Object Pool vụ nổ mảnh 3D (0 cấp phát runtime),
/// - Object Pool chữ nổi Billboard `"-350"`, `"NÉ SÁT NÚT!"` tại `y = 1.90m`, bay cao `+0.80m` trong `0.55s`.
final class MOBAHeroHUDAndHitFX {

    // MARK: - Camera Micro-Shake Callback

    /// Hook để bộ điều khiển Camera (`MOBACameraRig.triggerShake`) đăng ký nhận xung rung `0.10s` khi trúng chiêu.
    var onCameraMicroShake: ((_ intensityMeters: Float, _ durationSeconds: Float) -> Void)?

    /// Độ lệch rung vi mô dự phòng tính sẵn nếu bộ điều khiển muốn cộng trực tiếp vào vị trí Camera.
    private(set) var currentShakeOffset = SIMD3<Float>(0, 0, 0)
    private var shakeRemaining: Float = 0
    private var shakeDuration: Float = 0.10
    private var shakeIntensity: Float = 0.13
    private var shakeElapsed: Float = 0

    // MARK: - Dependencies & Parent Node

    private unowned let fxRoot: SCNNode
    private let thermal: ThermalManager

    // MARK: - Material Hit-Flash Tracking (Zero Material Leak)

    private struct SavedMaterialState {
        let material: SCNMaterial
        let originalEmissionContents: Any?
        let originalEmissionIntensity: CGFloat
    }

    private struct ActiveMaterialFlash {
        weak var rootNode: SCNNode?
        let savedMaterials: [SavedMaterialState]
        var remainingSeconds: Float
    }

    private var preparedMaterialRoots = Set<ObjectIdentifier>()
    private var cachedSnapshotsByRoot: [ObjectIdentifier: [SavedMaterialState]] = [:]
    private var activeFlashes: [ObjectIdentifier: ActiveMaterialFlash] = [:]
    private let hitFlashColor = UIColor(red: 1.00, green: 0.14, blue: 0.18, alpha: 1.0)

    // MARK: - Pooled 3D Impact Particle Bursts (Zero Runtime Allocation)

    private final class ImpactBurstRig {
        let holder: SCNNode
        let ringNode: SCNNode
        let ringMaterial: SCNMaterial
        let shardNodes: [SCNNode]
        let shardDirections: [SIMD3<Float>]
        let shardMaterial: SCNMaterial
        var elapsed: Float = 0
        var duration: Float = 0.26

        init(shardCount: Int = 8) {
            holder = SCNNode()
            holder.name = "moba_pooled_hit_burst"
            holder.isHidden = true

            ringMaterial = SCNMaterial()
            ringMaterial.lightingModel = .constant
            ringMaterial.diffuse.contents = UIColor.white
            ringMaterial.writesToDepthBuffer = false
            ringMaterial.blendMode = .add

            let torus = SCNTorus(ringRadius: 0.26, pipeRadius: 0.036)
            torus.ringSegmentCount = 16
            torus.pipeSegmentCount = 6
            torus.materials = [ringMaterial]
            ringNode = SCNNode(geometry: torus)
            ringNode.castsShadow = false
            holder.addChildNode(ringNode)

            shardMaterial = SCNMaterial()
            shardMaterial.lightingModel = .constant
            shardMaterial.diffuse.contents = UIColor.white
            shardMaterial.writesToDepthBuffer = false
            shardMaterial.blendMode = .add

            let shardGeo = SCNCone(topRadius: 0.0, bottomRadius: 0.055, height: 0.24)
            shardGeo.radialSegmentCount = 4
            shardGeo.materials = [shardMaterial]

            var nodes: [SCNNode] = []
            var dirs: [SIMD3<Float>] = []
            nodes.reserveCapacity(shardCount)
            dirs.reserveCapacity(shardCount)

            for i in 0..<shardCount {
                let angle = (Float(i) / Float(shardCount)) * (.pi * 2.0) + Float(i % 2) * 0.18
                let upward: Float = (i % 2 == 0) ? 0.62 : 0.36
                let rawDir = SIMD3<Float>(cos(angle), upward, sin(angle))
                let unitDir = simd_normalize(rawDir)

                let sNode = SCNNode(geometry: shardGeo)
                sNode.castsShadow = false
                holder.addChildNode(sNode)
                nodes.append(sNode)
                dirs.append(unitDir)
            }

            shardNodes = nodes
            shardDirections = dirs
        }
    }

    private var availableBursts: [ImpactBurstRig] = []
    private var activeBursts: [ImpactBurstRig] = []

    // MARK: - Pooled Floating Billboard Combat Texts (`"-350"`, `"NÉ SÁT NÚT!"`)

    private final class FloatingTextSlot {
        let node: SCNNode
        let material: SCNMaterial
        var startPos = SIMD3<Float>(0, 1.9, 0)
        var elapsed: Float = 0
        var duration: Float = 0.55

        init() {
            let plane = SCNPlane(width: 1.72, height: 0.46)
            material = SCNMaterial()
            material.lightingModel = .constant
            material.writesToDepthBuffer = false
            material.readsFromDepthBuffer = false
            plane.materials = [material]

            node = SCNNode(geometry: plane)
            node.name = "moba_pooled_floating_text"
            let billboard = SCNBillboardConstraint()
            billboard.freeAxes = .all
            node.constraints = [billboard]
            node.renderingOrder = 260
            node.castsShadow = false
            node.isHidden = true
        }
    }

    private var availableTextSlots: [FloatingTextSlot] = []
    private var activeTextSlots: [FloatingTextSlot] = []
    private var spawnJitterIndex: Int = 0

    // MARK: - Shared Cached Procedural Textures

    private let footRingTexture: UIImage
    private let hitboxRingTexture: UIImage
    private static var floatingTextCache: [String: UIImage] = [:]
    private static var continuousHPBarCache: [String: UIImage] = [:]
    private static let cacheLock = NSLock()

    // MARK: - Initialization

    init(
        fxRoot: SCNNode,
        thermal: ThermalManager = .shared,
        prewarmBurstCount: Int = 12,
        prewarmTextCount: Int = 14
    ) {
        self.fxRoot = fxRoot
        self.thermal = thermal
        self.footRingTexture = Self.makeFootPositioningRingTexture()
        self.hitboxRingTexture = Self.makeSubtleHitboxRingTexture()

        availableBursts.reserveCapacity(prewarmBurstCount)
        activeBursts.reserveCapacity(prewarmBurstCount)
        for _ in 0..<prewarmBurstCount {
            let rig = ImpactBurstRig(shardCount: 8)
            fxRoot.addChildNode(rig.holder)
            availableBursts.append(rig)
        }

        availableTextSlots.reserveCapacity(prewarmTextCount)
        activeTextSlots.reserveCapacity(prewarmTextCount)
        for _ in 0..<prewarmTextCount {
            let slot = FloatingTextSlot()
            fxRoot.addChildNode(slot.node)
            availableTextSlots.append(slot)
        }

        Self.prewarmCommonCombatTexts()
    }

    // MARK: - Hero HUD Factory

    /// Tạo bộ HUD 3D cho tướng người chơi (`radius = 0.56m` foot ring + chevron, `0.48m` hitbox ring, `y = 2.15m` HP Billboard).
    func makePlayerHUDRig(
        hero: PlayableHeroDefinition,
        hitboxRadiusMeters: Float = MOBAHeroHUDRig.defaultHitboxRadius,
        initialHP: Int = 3,
        maxHP: Int = 3,
        infiniteHP: Bool = false,
        attachTo parentNode: SCNNode? = nil
    ) -> MOBAHeroHUDRig {
        let rig = MOBAHeroHUDRig(
            isEnemy: false,
            accentColor: hero.primaryColor.uiColor,
            hitboxRadius: hitboxRadiusMeters,
            footRingTexture: footRingTexture,
            hitboxTexture: hitboxRingTexture,
            contactShadowTexture: Arena3DAssets.shared.contactShadowTexture
        )
        rig.updatePlayerHealth(hero: hero, hp: initialHP, maxHP: maxHP, infiniteHP: infiniteHP)
        if let parentNode {
            parentNode.addChildNode(rig.rootNode)
        }
        return rig
    }

    /// Tạo bộ HUD 3D cho tướng địch tung chiêu (`y = 2.10m` Avatar Tag + vòng chân đỏ + mũi tên hướng bắn).
    func makeEnemyHUDRig(
        enemy: HeroSkillDefinition,
        hitboxRadiusMeters: Float = 0.48,
        attachTo parentNode: SCNNode? = nil
    ) -> MOBAHeroHUDRig {
        let rig = MOBAHeroHUDRig(
            isEnemy: true,
            accentColor: enemy.color.uiColor,
            hitboxRadius: hitboxRadiusMeters,
            footRingTexture: footRingTexture,
            hitboxTexture: hitboxRingTexture,
            contactShadowTexture: Arena3DAssets.shared.contactShadowTexture
        )
        rig.applyEnemyCasterHeader(enemy: enemy)
        if let parentNode {
            parentNode.addChildNode(rig.rootNode)
        }
        return rig
    }

    /// Tách riêng bản sao `SCNMaterial` 1 lần duy nhất khi nạp model tướng (`.glb` hoặc fallback) để khi chớp đỏ không ảnh hưởng bản gốc.
    func registerHeroModelForHitFlash(_ heroVisualRoot: SCNNode) {
        let id = ObjectIdentifier(heroVisualRoot)
        guard !preparedMaterialRoots.contains(id) else { return }
        preparedMaterialRoots.insert(id)

        var snapshots: [SavedMaterialState] = []
        collectAndUnshareMaterials(node: heroVisualRoot, into: &snapshots)
        cachedSnapshotsByRoot[id] = snapshots
    }

    // MARK: - High-Level Combat Feedback Triggers

    /// Kích hoạt đồng bộ toàn bộ phản hồi Trúng Chiêu:
    /// 1) Chớp đỏ vật liệu tướng `0.12s`, 2) Rung vi mô Camera `0.10s`, 3) Vụ nổ mảnh 3D pooled, 4) Chữ nổi `"-350"` ở `y = 1.90m`.
    func triggerPlayerHitFeedback(
        on heroVisualRoot: SCNNode?,
        at worldXZ: SIMD2<Float>,
        damageText: String = "-350",
        burstColor: UIColor = UIColor(red: 1.00, green: 0.22, blue: 0.26, alpha: 1.0),
        shakeIntensityMeters: Float = 0.13,
        shakeDurationSeconds: Float = 0.10
    ) {
        if let heroVisualRoot {
            triggerRedMaterialFlash(on: heroVisualRoot, duration: 0.12)
        }
        triggerCameraMicroShake(intensityMeters: shakeIntensityMeters, durationSeconds: shakeDurationSeconds)
        spawnImpactBurst(at: worldXZ, impactHeight: 1.02, color: burstColor)
        spawnFloatingText(damageText, style: .damageCrimson, at: worldXZ, spawnY: 1.90)
    }

    /// Hiển thị chữ nổi `"NÉ SÁT NÚT!"` ở `y = 1.90m` bay lên `+0.80m` trong `0.55s` (kèm tia sáng vàng nhẹ nếu máy mát).
    func triggerNearMissFeedback(
        at worldXZ: SIMD2<Float>,
        text: String = "NÉ SÁT NÚT!"
    ) {
        spawnFloatingText(text, style: .nearMissGold, at: worldXZ, spawnY: 1.90)
        if thermal.allowSecondaryEffects {
            spawnImpactBurst(
                at: worldXZ,
                impactHeight: 0.92,
                color: UIColor(red: 1.00, green: 0.88, blue: 0.30, alpha: 1.0)
            )
        }
    }

    /// Hiển thị chữ nổi `"MIỄN THƯƠNG!"` khi chặn đòn bằng Khiên Băng Sương / Tốc Biến i-frame.
    func triggerImmuneBlockFeedback(
        at worldXZ: SIMD2<Float>,
        text: String = "MIỄN THƯƠNG!"
    ) {
        spawnFloatingText(text, style: .immuneAzure, at: worldXZ, spawnY: 1.90)
        if thermal.allowSecondaryEffects {
            spawnImpactBurst(
                at: worldXZ,
                impactHeight: 0.98,
                color: UIColor(red: 0.30, green: 0.92, blue: 1.00, alpha: 1.0)
            )
        }
    }

    // MARK: - Individual Feedback Primitives

    /// Chớp đỏ vật liệu tướng trong `0.12s` và khôi phục nguyên trạng `emission` gốc (0 rò rỉ `SCNMaterial`!).
    func triggerRedMaterialFlash(on heroVisualRoot: SCNNode, duration: Float = 0.12) {
        registerHeroModelForHitFlash(heroVisualRoot)
        let id = ObjectIdentifier(heroVisualRoot)
        guard let snapshots = cachedSnapshotsByRoot[id], !snapshots.isEmpty else { return }

        for item in snapshots {
            item.material.emission.contents = hitFlashColor
            item.material.emission.intensity = 1.0
        }

        if var existing = activeFlashes[id] {
            existing.remainingSeconds = max(existing.remainingSeconds, duration)
            activeFlashes[id] = existing
        } else {
            activeFlashes[id] = ActiveMaterialFlash(
                rootNode: heroVisualRoot,
                savedMaterials: snapshots,
                remainingSeconds: duration
            )
        }
    }

    /// Phát xung rung vi mô Camera trong `0.10s`.
    func triggerCameraMicroShake(intensityMeters: Float = 0.13, durationSeconds: Float = 0.10) {
        shakeIntensity = intensityMeters
        shakeDuration = max(0.03, durationSeconds)
        shakeRemaining = shakeDuration
        shakeElapsed = 0
        onCameraMicroShake?(intensityMeters, durationSeconds)
    }

    /// Bắn chùm hạt mảnh vỡ 3D từ Object Pool (0 cấp phát bộ nhớ trong trận).
    func spawnImpactBurst(
        at worldXZ: SIMD2<Float>,
        impactHeight: Float = 1.02,
        color: UIColor = UIColor(red: 1.00, green: 0.24, blue: 0.28, alpha: 1.0)
    ) {
        let maxActive = thermal.allowSecondaryEffects ? 12 : 4
        let rig: ImpactBurstRig
        if activeBursts.count >= maxActive, !activeBursts.isEmpty {
            rig = activeBursts.removeFirst()
        } else if let popped = availableBursts.popLast() {
            rig = popped
        } else if !activeBursts.isEmpty {
            rig = activeBursts.removeFirst()
        } else {
            return
        }

        rig.elapsed = 0
        rig.duration = 0.26
        rig.holder.position = SCNVector3(worldXZ.x, impactHeight, worldXZ.y)
        rig.holder.opacity = 1.0
        rig.holder.isHidden = false

        rig.ringMaterial.diffuse.contents = color
        rig.shardMaterial.diffuse.contents = color

        rig.ringNode.scale = SCNVector3(0.45, 1.0, 0.45)
        rig.ringNode.opacity = 1.0

        for idx in rig.shardNodes.indices {
            let sNode = rig.shardNodes[idx]
            let dir = rig.shardDirections[idx]
            sNode.position = SCNVector3(dir.x * 0.10, dir.y * 0.10, dir.z * 0.10)
            sNode.scale = SCNVector3(1, 1, 1)
            sNode.eulerAngles = SCNVector3(dir.z * 1.4, atan2(dir.x, dir.z), -dir.x * 1.4)
        }

        activeBursts.append(rig)
    }

    /// Hiện chữ nổi Billboard (`"-350"`, `"NÉ SÁT NÚT!"`) ở `y = 1.90m`, bay cao `+0.80m` và mờ dần trong `0.55s`.
    func spawnFloatingText(
        _ text: String,
        style: MOBAFloatingTextStyle,
        at worldXZ: SIMD2<Float>,
        spawnY: Float = 1.90,
        riseMeters: Float = 0.80,
        duration: Float = 0.55
    ) {
        let slot: FloatingTextSlot
        if let popped = availableTextSlots.popLast() {
            slot = popped
        } else if !activeTextSlots.isEmpty {
            slot = activeTextSlots.removeFirst()
        } else {
            return
        }

        spawnJitterIndex = (spawnJitterIndex + 1) & 3
        let jitterOffsets: [Float] = [-0.14, 0.14, -0.06, 0.08]
        let jx = jitterOffsets[spawnJitterIndex]

        slot.material.diffuse.contents = Self.cachedFloatingTextImage(text: text, style: style)
        slot.startPos = SIMD3<Float>(worldXZ.x + jx, spawnY, worldXZ.y)
        slot.elapsed = 0
        slot.duration = max(0.20, duration)
        slot.node.position = SCNVector3(slot.startPos.x, slot.startPos.y, slot.startPos.z)
        slot.node.scale = SCNVector3(0.68, 0.68, 0.68)
        slot.node.opacity = 1.0
        slot.node.isHidden = false

        activeTextSlots.append(slot)
    }

    // MARK: - Per-Frame Update & Reset (Zero Allocation)

    /// Cập nhật thời gian chớp đỏ vật liệu `0.12s`, rung Camera `0.10s`, chùm mảnh vỡ 3D và chữ nổi `0.55s`.
    func update(dt: Float) {
        // 1. Khôi phục vật liệu sau 0.12s chớp đỏ
        if !activeFlashes.isEmpty {
            var finishedKeys: [ObjectIdentifier] = []
            for (key, var entry) in activeFlashes {
                entry.remainingSeconds -= dt
                if entry.remainingSeconds <= 0 || entry.rootNode == nil {
                    restoreMaterials(entry.savedMaterials)
                    finishedKeys.append(key)
                } else {
                    activeFlashes[key] = entry
                }
            }
            for key in finishedKeys {
                activeFlashes.removeValue(forKey: key)
            }
        }

        // 2. Cập nhật dao động tắt dần cho Camera micro-shake 0.10s
        if shakeRemaining > 0 {
            shakeRemaining = max(0, shakeRemaining - dt)
            shakeElapsed += dt
            let progress = 1.0 - (shakeRemaining / shakeDuration)
            let damping = (1.0 - progress) * (1.0 - progress)
            let ox = sin(shakeElapsed * 92.0) * shakeIntensity * damping
            let oz = cos(shakeElapsed * 76.0) * shakeIntensity * 0.85 * damping
            currentShakeOffset = SIMD3<Float>(ox, 0, oz)
        } else {
            currentShakeOffset = .zero
        }

        // 3. Cập nhật chùm mảnh vỡ 3D pooled
        for i in stride(from: activeBursts.count - 1, through: 0, by: -1) {
            let rig = activeBursts[i]
            rig.elapsed += dt
            let t = min(1.0, rig.elapsed / rig.duration)
            let easeOut = 1.0 - (1.0 - t) * (1.0 - t)

            let ringScale = 0.45 + easeOut * 2.15
            rig.ringNode.scale = SCNVector3(ringScale, 1.0, ringScale)
            rig.ringNode.opacity = CGFloat(max(0, 1.0 - t * 1.25))

            for sIdx in rig.shardNodes.indices {
                let sNode = rig.shardNodes[sIdx]
                let dir = rig.shardDirections[sIdx]
                let dist = 0.10 + easeOut * 1.08
                let gravityDrop = 1.45 * t * t
                sNode.position = SCNVector3(
                    dir.x * dist,
                    dir.y * dist - gravityDrop * 0.35,
                    dir.z * dist
                )
                let shrink = max(0.05, 1.0 - t * 0.85)
                sNode.scale = SCNVector3(shrink, shrink, shrink)
            }
            rig.holder.opacity = CGFloat(1.0 - t)

            if rig.elapsed >= rig.duration {
                rig.holder.isHidden = true
                activeBursts.remove(at: i)
                availableBursts.append(rig)
            }
        }

        // 4. Cập nhật chữ nổi Billboard 3D (`y = 1.90m -> +0.80m` trong `0.55s`)
        for i in stride(from: activeTextSlots.count - 1, through: 0, by: -1) {
            let slot = activeTextSlots[i]
            slot.elapsed += dt
            let t = min(1.0, slot.elapsed / slot.duration)

            // Hiệu ứng nảy Pop-in trong 15% đầu rồi bay mượt lên cao +0.80m
            let popScale: Float
            if t < 0.15 {
                popScale = 0.68 + (t / 0.15) * 0.46 // 0.68 -> 1.14
            } else if t < 0.30 {
                popScale = 1.14 - ((t - 0.15) / 0.15) * 0.14 // 1.14 -> 1.00
            } else {
                popScale = 1.00
            }

            let easeRise = 1.0 - pow(1.0 - t, 2.2)
            let currentY = slot.startPos.y + 0.80 * easeRise
            slot.node.position = SCNVector3(slot.startPos.x, currentY, slot.startPos.z)
            slot.node.scale = SCNVector3(popScale, popScale, popScale)

            if t > 0.56 {
                let fade = 1.0 - ((t - 0.56) / 0.44)
                slot.node.opacity = CGFloat(max(0, fade))
            } else {
                slot.node.opacity = 1.0
            }

            if slot.elapsed >= slot.duration {
                slot.node.isHidden = true
                activeTextSlots.remove(at: i)
                availableTextSlots.append(slot)
            }
        }
    }

    /// Khôi phục tức thì mọi vật liệu đang chớp đỏ và thu hồi toàn bộ particle/text về Pool khi Reset ván đấu.
    func resetAll() {
        for (_, entry) in activeFlashes {
            restoreMaterials(entry.savedMaterials)
        }
        activeFlashes.removeAll(keepingCapacity: true)
        shakeRemaining = 0
        currentShakeOffset = .zero

        for rig in activeBursts {
            rig.holder.isHidden = true
            availableBursts.append(rig)
        }
        activeBursts.removeAll(keepingCapacity: true)

        for slot in activeTextSlots {
            slot.node.isHidden = true
            availableTextSlots.append(slot)
        }
        activeTextSlots.removeAll(keepingCapacity: true)
    }

    // MARK: - Material Cloning & Safe Restoration Helpers

    private func collectAndUnshareMaterials(node: SCNNode, into list: inout [SavedMaterialState]) {
        if node.name == "moba_hud_ignore_flash" {
            return
        }
        if let origGeo = node.geometry {
            let uniqueGeo = origGeo.copy() as! SCNGeometry
            var clonedMaterials: [SCNMaterial] = []
            clonedMaterials.reserveCapacity(origGeo.materials.count)

            for mat in origGeo.materials {
                let cloned = mat.copy() as! SCNMaterial
                clonedMaterials.append(cloned)
                list.append(SavedMaterialState(
                    material: cloned,
                    originalEmissionContents: cloned.emission.contents,
                    originalEmissionIntensity: cloned.emission.intensity
                ))
            }
            uniqueGeo.materials = clonedMaterials
            node.geometry = uniqueGeo
        }
        for child in node.childNodes {
            collectAndUnshareMaterials(node: child, into: &list)
        }
    }

    private func restoreMaterials(_ saved: [SavedMaterialState]) {
        for item in saved {
            item.material.emission.contents = item.originalEmissionContents
            item.material.emission.intensity = item.originalEmissionIntensity
        }
    }

    // MARK: - Cached Textures for Foot Ring, Continuous HP & Floating Combat Text

    private static func prewarmCommonCombatTexts() {
        let presets: [(String, MOBAFloatingTextStyle)] = [
            ("-350", .damageCrimson),
            ("-250", .damageCrimson),
            ("-450", .damageCrimson),
            ("-1 TIM", .damageCrimson),
            ("NÉ SÁT NÚT!", .nearMissGold),
            ("NÉ HOÀN HẢO!", .dodgeCyan),
            ("MIỄN THƯƠNG!", .immuneAzure)
        ]
        for (txt, style) in presets {
            _ = cachedFloatingTextImage(text: txt, style: style)
        }
    }

    private static func cachedFloatingTextImage(text: String, style: MOBAFloatingTextStyle) -> UIImage {
        let key = "\(style)_\(text)"
        cacheLock.lock()
        if let hit = floatingTextCache[key] {
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()

        let size = CGSize(width: 320, height: 86)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = false

        let fillColor: UIColor
        let glowColor: UIColor
        switch style {
        case .damageCrimson:
            fillColor = UIColor(red: 1.00, green: 0.28, blue: 0.30, alpha: 1.0)
            glowColor = UIColor(red: 0.42, green: 0.02, blue: 0.06, alpha: 0.95)
        case .nearMissGold:
            fillColor = UIColor(red: 1.00, green: 0.88, blue: 0.28, alpha: 1.0)
            glowColor = UIColor(red: 0.42, green: 0.24, blue: 0.02, alpha: 0.95)
        case .dodgeCyan:
            fillColor = UIColor(red: 0.30, green: 0.96, blue: 1.00, alpha: 1.0)
            glowColor = UIColor(red: 0.04, green: 0.26, blue: 0.38, alpha: 0.95)
        case .immuneAzure:
            fillColor = UIColor(red: 0.72, green: 0.94, blue: 1.00, alpha: 1.0)
            glowColor = UIColor(red: 0.08, green: 0.28, blue: 0.48, alpha: 0.95)
        }

        let img = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let font = UIFont.systemFont(ofSize: text.count > 7 ? 27 : 34, weight: .black)
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center

            // Vẽ viền đen dày sắc nét chuẩn combat text Liên Quân
            let strokeAttrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .paragraphStyle: paragraph,
                .strokeColor: UIColor(red: 0.03, green: 0.04, blue: 0.08, alpha: 0.98),
                .foregroundColor: glowColor,
                .strokeWidth: -7.0
            ]
            let fillAttrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .paragraphStyle: paragraph,
                .foregroundColor: fillColor
            ]

            let ns = text as NSString
            let textSize = ns.size(withAttributes: fillAttrs)
            let drawRect = CGRect(
                x: 0,
                y: (size.height - textSize.height) * 0.5,
                width: size.width,
                height: textSize.height + 6
            )
            ns.draw(in: drawRect.offsetBy(dx: 0, dy: 2), withAttributes: strokeAttrs)
            ns.draw(in: drawRect, withAttributes: strokeAttrs)
            ns.draw(in: drawRect, withAttributes: fillAttrs)
        }

        cacheLock.lock()
        if floatingTextCache.count > 72 {
            floatingTextCache.removeAll(keepingCapacity: true)
        }
        floatingTextCache[key] = img
        cacheLock.unlock()
        return img
    }

    fileprivate static func renderSegmentedMOBAHealthBar(
        hero: PlayableHeroDefinition,
        filledSubSteps20: Int,
        infiniteHP: Bool
    ) -> UIImage {
        let clampedSteps = max(0, min(20, filledSubSteps20))
        let key = "cont20_\(hero.id)_\(clampedSteps)_\(infiniteHP ? 1 : 0)"

        cacheLock.lock()
        if let hit = continuousHPBarCache[key] {
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()

        let portrait = HeroAvatarRenderer.shared.avatar(for: hero, size: 72)
        let size = CGSize(width: 244, height: 68)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = false

        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext

            let panelRect = CGRect(x: 44, y: 14, width: 192, height: 42)
            let panelPath = UIBezierPath(roundedRect: panelRect, cornerRadius: 10)
            cg.setFillColor(UIColor(red: 0.04, green: 0.07, blue: 0.12, alpha: 0.90).cgColor)
            cg.addPath(panelPath.cgPath)
            cg.fillPath()

            cg.setStrokeColor(UIColor(red: 0.88, green: 0.74, blue: 0.36, alpha: 0.88).cgColor)
            cg.setLineWidth(1.8)
            cg.addPath(panelPath.cgPath)
            cg.strokePath()

            let nameAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 13, weight: .heavy),
                .foregroundColor: UIColor.white
            ]
            let title = infiniteHP ? "\(hero.name) · ∞" : hero.name
            (title as NSString).draw(at: CGPoint(x: 66, y: 17), withAttributes: nameAttrs)

            let barBg = CGRect(x: 66, y: 36, width: 158, height: 13)
            let barBgPath = UIBezierPath(roundedRect: barBg, cornerRadius: 4)
            cg.setFillColor(UIColor(red: 0.12, green: 0.15, blue: 0.22, alpha: 1.0).cgColor)
            cg.addPath(barBgPath.cgPath)
            cg.fillPath()

            let ratio = infiniteHP ? 1.0 : (CGFloat(clampedSteps) / 20.0)
            if ratio > 0 {
                let barColor: UIColor
                if infiniteHP {
                    barColor = UIColor(red: 0.24, green: 0.90, blue: 1.00, alpha: 1.0)
                } else if ratio <= 0.30 {
                    barColor = UIColor(red: 1.00, green: 0.26, blue: 0.28, alpha: 1.0)
                } else if ratio <= 0.55 {
                    barColor = UIColor(red: 1.00, green: 0.78, blue: 0.24, alpha: 1.0)
                } else {
                    barColor = UIColor(red: 0.22, green: 0.92, blue: 0.44, alpha: 1.0)
                }

                let fillRect = CGRect(
                    x: barBg.minX + 1.5,
                    y: barBg.minY + 1.5,
                    width: (barBg.width - 3.0) * ratio,
                    height: barBg.height - 3.0
                )
                let fillPath = UIBezierPath(roundedRect: fillRect, cornerRadius: 3)
                cg.setFillColor(barColor.cgColor)
                cg.addPath(fillPath.cgPath)
                cg.fillPath()
            }

            // Vạch chia 5 khoang máu chuẩn Liên Quân Mobile
            cg.setStrokeColor(UIColor(red: 0.04, green: 0.07, blue: 0.12, alpha: 0.85).cgColor)
            cg.setLineWidth(1.6)
            for tick in 1..<5 {
                let tx = barBg.minX + barBg.width * (CGFloat(tick) / 5.0)
                cg.move(to: CGPoint(x: tx, y: barBg.minY + 1))
                cg.addLine(to: CGPoint(x: tx, y: barBg.maxY - 1))
            }
            cg.strokePath()

            portrait.draw(in: CGRect(x: 4, y: 6, width: 56, height: 56))
        }

        cacheLock.lock()
        continuousHPBarCache[key] = img
        cacheLock.unlock()
        return img
    }

    private static func makeFootPositioningRingTexture() -> UIImage {
        let size = CGSize(width: 256, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let center = CGPoint(x: 128, y: 128)

            // Ánh sáng nền mờ bên trong vòng chân
            let glowColors = [
                UIColor.white.withAlphaComponent(0.0).cgColor,
                UIColor.white.withAlphaComponent(0.10).cgColor,
                UIColor.white.withAlphaComponent(0.28).cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glowColors, locations: [0.55, 0.86, 1.0]) {
                cg.drawRadialGradient(grad, startCenter: center, startRadius: 10, endCenter: center, endRadius: 118, options: [])
            }

            // Vòng định vị sắc nét bên ngoài
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.95).cgColor)
            cg.setLineWidth(5.5)
            cg.strokeEllipse(in: CGRect(x: 10, y: 10, width: 236, height: 236))

            // Vòng khắc cổ ngữ đứt nét bên trong
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.46).cgColor)
            cg.setLineWidth(2.2)
            cg.setLineDash(phase: 0, lengths: [16, 10])
            cg.strokeEllipse(in: CGRect(x: 24, y: 24, width: 208, height: 208))

            // Cung sáng nhấn mạnh phía trước mặt tướng (đáy ảnh y -> 256 ứng với trục +Z sau khi xoay -90° quanh X)
            cg.setLineDash(phase: 0, lengths: [])
            let frontArc = UIBezierPath(
                arcCenter: center,
                radius: 118,
                startAngle: .pi * 0.30,
                endAngle: .pi * 0.70,
                clockwise: true
            )
            cg.setStrokeColor(UIColor.white.cgColor)
            cg.setLineWidth(9.0)
            cg.addPath(frontArc.cgPath)
            cg.strokePath()
        }
    }

    private static func makeSubtleHitboxRingTexture() -> UIImage {
        let size = CGSize(width: 192, height: 192)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.88).cgColor)
            cg.setLineWidth(3.5)
            cg.setLineDash(phase: 0, lengths: [10, 8])
            cg.strokeEllipse(in: CGRect(x: 8, y: 8, width: 176, height: 176))
        }
    }
}
