import SceneKit
import UIKit
import Combine
import simd

/// Trạng thái HUD được tiết lưu (~1-3 lần/giây) kèm thông tin Avatar tướng vừa tung chiêu.
final class ArenaHUDState: ObservableObject {
    @Published var score: Int = 0
    @Published var elapsedSeconds: Int = 0
    @Published var hp: Int = 3
    @Published var maxHP: Int = 3
    @Published var infiniteHP: Bool = false
    @Published var waveLevel: Int = 1
    @Published var skillsDodged: Int = 0
    @Published var nearMissCount: Int = 0
    @Published var calloutText: String = ""
    @Published var activeEnemyBanner: HeroSkillDefinition? = nil
    @Published var isPausedByUser: Bool = false
    @Published var gameOverSummary: RunSummary? = nil

    // Trạng thái hồi chiêu đọc nhẹ bởi lớp UIKit điều khiển (không kích hoạt SwiftUI body diff)
    var liveDashCooldown: Float = 0
    var liveFlickerCooldown: Float = 0
    var liveShieldCooldown: Float = 0
}

/// Các lệnh điều khiển từ lớp cảm ứng đa chạm UIKit gửi sang luồng mô phỏng 3D.
enum PendingSkillCommand {
    case dash(SIMD2<Float>)
    case flicker(SIMD2<Float>)
    case shield
}

enum AimPreviewKind {
    case dash
    case flicker
}

/// Bộ điều khiển Đấu Trường 3D SceneKit (Metal) chuẩn góc nhìn MOBA Liên Quân Mobile.
final class DodgeArena3DController: NSObject, SCNSceneRendererDelegate {
    let scene = SCNScene()

    // MARK: - Dependencies
    private let mode: GameMode
    private let settings: PerformanceSettings
    private let thermal: ThermalManager
    private let scoreStore: ScoreStore
    private weak var hudState: ArenaHUDState?

    // MARK: - 3D Coordinate Constants
    private let halfWidthSim: Float = 340.0
    private let halfDepthSim: Float = 166.0
    private let s: Float = Arena3DAssets.worldScale // 0.025m / pt

    // MARK: - Scene Graph & Camera
    private let worldRoot = SCNNode()
    private let fxRoot = SCNNode()
    private let cameraNode = SCNNode()
    private var currentCamPos = SIMD3<Float>(0, 12.8, 10.0)

    // MARK: - 3D Pools
    private var ringTelegraphPool: Node3DPool!
    private var fillCirclePool: Node3DPool!
    private var beamTelegraphPool: Node3DPool!
    private var boltProjectilePool: Node3DPool!
    private var orbProjectilePool: Node3DPool!
    private var crescentProjectilePool: Node3DPool!
    private var eruptionPillarPool: Node3DPool!
    private var shockwaveTorusPool: Node3DPool!

    // MARK: - 3D Player & Enemy Caster Phantoms
    private var currentPlayableHeroID: String = ""
    private var playerRig: Arena3DAssets.Hero3DRig!
    private var aimArrowNode: SCNNode!
    private var aimLandingRingNode: SCNNode!

    private struct ActiveCasterPhantom {
        let rig: Arena3DAssets.Hero3DRig
        var remainingTime: Float
        var lungePhase: Float
    }
    private var enemyCasterRigs: [String: ActiveCasterPhantom] = [:]

    // MARK: - Thread-Safe Input Bridge
    private let inputLock = NSLock()
    private var inputMoveVector = SIMD2<Float>(0, 0)
    private var inputAimPreview: (kind: AimPreviewKind, dir: SIMD2<Float>)? = nil
    private var pendingCommands: [PendingSkillCommand] = []
    private var pendingRestart: Bool = false
    private var pendingThemeRefresh: Bool = false

    // MARK: - Gameplay Simulation State
    private var playerPos = SIMD2<Float>(0, 0)
    private var playerFacing = SIMD2<Float>(0, 1)
    private let playerHitRadius: Float = 13.0
    private let playerMoveSpeed: Float = 234.0
    private var runCyclePhase: Float = 0

    private var hp: Int = 3
    private var maxHP: Int = 3
    private var infiniteHP: Bool = false
    private var invulnTimer: Float = 0
    private var damageFlashTimer: Float = 0
    private var lastOverheadHPKey: String = ""

    // Cooldowns
    private var dashActiveTimer: Float = 0
    private var dashDirection = SIMD2<Float>(1, 0)
    private let dashDuration: Float = 0.17
    private let dashSpeed: Float = 720.0
    private var dashCooldown: Float = 0
    let dashMaxCooldown: Float = 4.2

    private var flickerCooldown: Float = 0
    let flickerMaxCooldown: Float = 11.0
    private let flickerDistance: Float = 148.0

    private var shieldCooldown: Float = 0
    let shieldMaxCooldown: Float = 9.5
    private let shieldActiveDuration: Float = 0.62

    // Active Hazards & FX
    private var hazards: [ActiveHazard3D] = []
    private var activeShockwaves: [(node: SCNNode, elapsed: Float, duration: Float, startScale: Float, endScale: Float)] = []
    private var heroPool: [HeroSkillDefinition] = []
    private var rng = SplitMix64Generator(seed: 1)

    private var lastUpdateTime: TimeInterval = 0
    private var elapsedTime: Float = 0
    private var spawnTimer: Float = 0.75
    private var speedMultiplier: Float = 1.0
    private var score: Int = 0
    private var skillsDodged: Int = 0
    private var nearMissCount: Int = 0
    private var hitsTaken: Int = 0
    private var dodgedByHero: [String: Int] = [:]
    private var hitByHero: [String: Int] = [:]
    private var isGameOver: Bool = false
    private var isExternallyPaused: Bool = false

    // Throttled HUD tracking
    private var publishedScore: Int = -1
    private var publishedSeconds: Int = -1
    private var publishedHP: Int = -1
    private var publishedWave: Int = -1
    private var publishedDodged: Int = -1
    private var calloutTimer: Float = 0

    // Haptics
    private var impactLight: UIImpactFeedbackGenerator?
    private var impactHeavy: UIImpactFeedbackGenerator?

    // MARK: - Init

    init(
        mode: GameMode,
        hudState: ArenaHUDState,
        settings: PerformanceSettings = .shared,
        thermal: ThermalManager = .shared,
        scoreStore: ScoreStore = .shared
    ) {
        self.mode = mode
        self.hudState = hudState
        self.settings = settings
        self.thermal = thermal
        self.scoreStore = scoreStore
        super.init()

        setup3DScene()
        configureModeParameters()
        resetMatchInternal()
        SoundEngine.shared.startIfNeeded(enabled: settings.soundEnabled)
    }

    // MARK: - Public Controls API (Called from Main Thread UI)

    func setJoystickVector(_ vector: SIMD2<Float>) {
        inputLock.lock()
        inputMoveVector = vector
        inputLock.unlock()
    }

    func setAimPreview(kind: AimPreviewKind?, direction: SIMD2<Float>) {
        inputLock.lock()
        if let kind {
            inputAimPreview = (kind, direction)
        } else {
            inputAimPreview = nil
        }
        inputLock.unlock()
    }

    func enqueueSkill(_ cmd: PendingSkillCommand) {
        inputLock.lock()
        pendingCommands.append(cmd)
        inputLock.unlock()
    }

    func setExternallyPaused(_ paused: Bool) {
        inputLock.lock()
        isExternallyPaused = paused
        if paused {
            inputMoveVector = .zero
            inputAimPreview = nil
        } else {
            lastUpdateTime = 0
        }
        inputLock.unlock()
    }

    func requestRestart() {
        inputLock.lock()
        isExternallyPaused = false
        pendingRestart = true
        inputLock.unlock()
    }

    func requestVisualThemeRefresh() {
        inputLock.lock()
        pendingThemeRefresh = true
        inputLock.unlock()
    }

    // MARK: - 3D Scene & Pools Initialization

    private func setup3DScene() {
        scene.background.contents = settings.oledPureDark
            ? UIColor(red: 0.02, green: 0.03, blue: 0.06, alpha: 1.0)
            : UIColor(red: 0.05, green: 0.08, blue: 0.14, alpha: 1.0)

        scene.rootNode.addChildNode(worldRoot)
        scene.rootNode.addChildNode(fxRoot)

        // Dựng bản đồ Đấu Trường 3D
        Arena3DAssets.shared.buildBattlefield(
            in: worldRoot,
            halfWidthSim: halfWidthSim,
            halfDepthSim: halfDepthSim,
            oledPureDark: settings.oledPureDark
        )

        // Camera 3D góc nghiêng chuẩn MOBA Liên Quân Mobile
        let cam = SCNCamera()
        cam.fieldOfView = 43.0
        cam.zNear = 1.0
        cam.zFar = 45.0
        cam.wantsHDR = false // Tắt HDR post-processing để giữ GPU mát lạnh!
        cameraNode.camera = cam
        applyCameraPresetImmediately()
        scene.rootNode.addChildNode(cameraNode)

        // Khởi tạo các bộ Pool 3D (mỗi node có material riêng để đổi màu tức thì không tốn cấp phát)
        build3DPools()

        // Dựng tướng 3D người chơi đã chọn
        rebuildPlayableHeroIfNeeded()

        // Dựng mũi tên ngắm 3D dưới mặt đất cho Tốc Biến / Lướt
        buildAimIndicators()
    }

    private func build3DPools() {
        let assets = Arena3DAssets.shared

        ringTelegraphPool = Node3DPool(parent: fxRoot, prewarmCount: 22) {
            let plane = SCNPlane(width: 1.0, height: 1.0)
            let mat = SCNMaterial()
            mat.lightingModel = .constant
            mat.diffuse.contents = assets.magicRingTexture
            mat.writesToDepthBuffer = false
            mat.blendMode = .add
            plane.materials = [mat]
            let child = SCNNode(geometry: plane)
            child.eulerAngles.x = -.pi * 0.5
            let holder = SCNNode()
            holder.addChildNode(child)
            return holder
        }

        fillCirclePool = Node3DPool(parent: fxRoot, prewarmCount: 22) {
            let plane = SCNPlane(width: 1.0, height: 1.0)
            let mat = SCNMaterial()
            mat.lightingModel = .constant
            mat.diffuse.contents = assets.magicFillTexture
            mat.writesToDepthBuffer = false
            mat.blendMode = .add
            plane.materials = [mat]
            let child = SCNNode(geometry: plane)
            child.eulerAngles.x = -.pi * 0.5
            let holder = SCNNode()
            holder.addChildNode(child)
            return holder
        }

        beamTelegraphPool = Node3DPool(parent: fxRoot, prewarmCount: 26) {
            // Plane rộng 1m đặt lệch +0.5m theo trục +X cục bộ để gốc (0,0,0) nằm đúng tại điểm bắn
            let plane = SCNPlane(width: 1.0, height: 1.0)
            let mat = SCNMaterial()
            mat.lightingModel = .constant
            mat.diffuse.contents = assets.corridorTexture
            mat.writesToDepthBuffer = false
            mat.blendMode = .add
            plane.materials = [mat]

            let child = SCNNode(geometry: plane)
            child.eulerAngles.x = -.pi * 0.5
            child.position = SCNVector3(0.5, 0, 0)

            let pivot = SCNNode()
            pivot.addChildNode(child)
            return pivot
        }

        boltProjectilePool = Node3DPool(parent: fxRoot, prewarmCount: 26) {
            // Mũi giáo / Móc xích / Đạn bắn tỉa 3D hướng dọc trục +Z cục bộ
            let holder = SCNNode()
            let mat = SCNMaterial()
            mat.lightingModel = .constant
            mat.diffuse.contents = UIColor.white

            let coreMat = SCNMaterial()
            coreMat.lightingModel = .constant
            coreMat.diffuse.contents = UIColor.white

            let tip = SCNCone(topRadius: 0, bottomRadius: 0.20, height: 0.72)
            tip.radialSegmentCount = 8
            tip.materials = [mat]
            let tipNode = SCNNode(geometry: tip)
            tipNode.eulerAngles.x = .pi * 0.5
            tipNode.position = SCNVector3(0, 0, 0.24)
            tipNode.name = "tint"
            holder.addChildNode(tipNode)

            let shaft = SCNCylinder(radius: 0.085, height: 0.78)
            shaft.radialSegmentCount = 8
            shaft.materials = [coreMat]
            let shaftNode = SCNNode(geometry: shaft)
            shaftNode.eulerAngles.x = .pi * 0.5
            shaftNode.position = SCNVector3(0, 0, -0.22)
            holder.addChildNode(shaftNode)

            return holder
        }

        orbProjectilePool = Node3DPool(parent: fxRoot, prewarmCount: 16) {
            // Cầu lửa / Hồ quang đạn 3D 2 lớp (nhân trắng sáng + vỏ hào quang màu)
            let holder = SCNNode()

            let inner = SCNSphere(radius: 0.20)
            inner.segmentCount = 10
            let innerMat = SCNMaterial()
            innerMat.lightingModel = .constant
            innerMat.diffuse.contents = UIColor.white
            inner.materials = [innerMat]
            holder.addChildNode(SCNNode(geometry: inner))

            let outer = SCNSphere(radius: 0.36)
            outer.segmentCount = 12
            let outerMat = SCNMaterial()
            outerMat.lightingModel = .constant
            outerMat.diffuse.contents = UIColor.white
            outerMat.writesToDepthBuffer = false
            outerMat.blendMode = .add
            outer.materials = [outerMat]
            let outerNode = SCNNode(geometry: outer)
            outerNode.name = "tint"
            holder.addChildNode(outerNode)

            return holder
        }

        crescentProjectilePool = Node3DPool(parent: fxRoot, prewarmCount: 14) {
            // Lưỡi cắt bán nguyệt 3D (Yue / Krixi)
            let holder = SCNNode()
            let mat = SCNMaterial()
            mat.lightingModel = .constant
            mat.diffuse.contents = UIColor.white
            mat.blendMode = .add

            let torus = SCNTorus(ringRadius: 0.34, pipeRadius: 0.075)
            torus.ringSegmentCount = 14
            torus.pipeSegmentCount = 8
            torus.materials = [mat]
            let ringNode = SCNNode(geometry: torus)
            ringNode.scale = SCNVector3(1.15, 0.55, 1.35)
            ringNode.name = "tint"
            holder.addChildNode(ringNode)

            let wingCore = SCNBox(width: 0.52, height: 0.06, length: 0.26, chamferRadius: 0.03)
            let whiteMat = SCNMaterial()
            whiteMat.lightingModel = .constant
            whiteMat.diffuse.contents = UIColor.white
            wingCore.materials = [whiteMat]
            holder.addChildNode(SCNNode(geometry: wingCore))

            return holder
        }

        eruptionPillarPool = Node3DPool(parent: fxRoot, prewarmCount: 12) {
            // Trụ băng / Trụ ánh sáng / Vòm lửa 3D trồi thẳng từ mặt đất khi vòng AoE phát nổ!
            let holder = SCNNode()
            let mat = SCNMaterial()
            mat.lightingModel = .constant
            mat.diffuse.contents = UIColor.white
            mat.writesToDepthBuffer = false
            mat.blendMode = .add

            let cyl = SCNCylinder(radius: 0.48, height: 1.85)
            cyl.radialSegmentCount = 14
            cyl.materials = [mat]
            let cylNode = SCNNode(geometry: cyl)
            cylNode.position = SCNVector3(0, 0.925, 0)
            cylNode.name = "tint"
            holder.addChildNode(cylNode)

            return holder
        }

        shockwaveTorusPool = Node3DPool(parent: fxRoot, prewarmCount: 12) {
            let torus = SCNTorus(ringRadius: 0.5, pipeRadius: 0.045)
            torus.ringSegmentCount = 18
            torus.pipeSegmentCount = 6
            let mat = SCNMaterial()
            mat.lightingModel = .constant
            mat.diffuse.contents = UIColor.white
            mat.writesToDepthBuffer = false
            mat.blendMode = .add
            torus.materials = [mat]
            let node = SCNNode(geometry: torus)
            node.name = "tint"
            return node
        }
    }

    private func rebuildPlayableHeroIfNeeded() {
        let hero = settings.selectedPlayableHero
        guard hero.id != currentPlayableHeroID || playerRig == nil else { return }
        playerRig?.rootNode.removeFromParentNode()

        currentPlayableHeroID = hero.id
        playerRig = Arena3DAssets.shared.buildPlayableHeroRig(hero: hero, hitboxRadiusSim: playerHitRadius)
        worldRoot.addChildNode(playerRig.rootNode)
        lastOverheadHPKey = ""
        updatePlayerOverheadTexture()
    }

    private func buildAimIndicators() {
        let assets = Arena3DAssets.shared

        let arrowPlane = SCNPlane(width: 1.0, height: 0.55)
        let arrowMat = SCNMaterial()
        arrowMat.lightingModel = .constant
        arrowMat.diffuse.contents = assets.aimArrowTexture
        arrowMat.multiply.contents = UIColor(red: 1.0, green: 0.85, blue: 0.28, alpha: 0.85)
        arrowMat.writesToDepthBuffer = false
        arrowMat.blendMode = .add
        arrowPlane.materials = [arrowMat]

        let arrowChild = SCNNode(geometry: arrowPlane)
        arrowChild.eulerAngles.x = -.pi * 0.5
        arrowChild.position = SCNVector3(0.5, 0, 0)

        aimArrowNode = SCNNode()
        aimArrowNode.addChildNode(arrowChild)
        aimArrowNode.isHidden = true
        fxRoot.addChildNode(aimArrowNode)

        let ringPlane = SCNPlane(width: 0.9, height: 0.9)
        let ringMat = SCNMaterial()
        ringMat.lightingModel = .constant
        ringMat.diffuse.contents = assets.magicRingTexture
        ringMat.multiply.contents = UIColor(red: 1.0, green: 0.85, blue: 0.28, alpha: 0.95)
        ringMat.writesToDepthBuffer = false
        ringMat.blendMode = .add
        ringPlane.materials = [ringMat]

        let ringChild = SCNNode(geometry: ringPlane)
        ringChild.eulerAngles.x = -.pi * 0.5
        aimLandingRingNode = SCNNode()
        aimLandingRingNode.addChildNode(ringChild)
        aimLandingRingNode.isHidden = true
        fxRoot.addChildNode(aimLandingRingNode)
    }

    private func applyCameraPresetImmediately() {
        switch settings.cameraPreset {
        case .mobaStandard:
            currentCamPos = SIMD3<Float>(0, 11.4, 9.2)
            cameraNode.eulerAngles = SCNVector3(-0.90, 0, 0) // ~51.5° chuẩn Liên Quân
        case .tacticalHigh:
            currentCamPos = SIMD3<Float>(0, 14.0, 6.8)
            cameraNode.eulerAngles = SCNVector3(-1.12, 0, 0) // ~64° góc cao rõ Hitbox
        }
        cameraNode.position = SCNVector3(currentCamPos.x, currentCamPos.y, currentCamPos.z)
    }

    // MARK: - Match Setup & Reset

    private func configureModeParameters() {
        switch mode {
        case .endless:
            heroPool = HeroSkillDefinition.allSixteen
            speedMultiplier = 1.0
            maxHP = 3
            infiniteHP = false
            rng = SplitMix64Generator(seed: UInt64.random(in: 1...UInt64.max))
        case .dailyChallenge(let dateKey):
            heroPool = HeroSkillDefinition.allSixteen
            speedMultiplier = 1.05
            maxHP = 3
            infiniteHP = false
            rng = SplitMix64Generator(seed: SplitMix64Generator.seed(forDateKey: dateKey))
        case .customPractice(let cfg):
            let chosen = cfg.selectedHeroIDs.compactMap(HeroSkillDefinition.byID)
            heroPool = chosen.isEmpty ? HeroSkillDefinition.allSixteen : chosen
            speedMultiplier = cfg.speedMultiplier
            maxHP = 3
            infiniteHP = cfg.infiniteHealth
            rng = SplitMix64Generator(seed: UInt64.random(in: 1...UInt64.max))
        }
    }

    private func resetMatchInternal() {
        for h in hazards {
            releaseHazardNodes(h)
        }
        hazards.removeAll(keepingCapacity: true)

        for sw in activeShockwaves {
            shockwaveTorusPool.release(sw.node)
        }
        activeShockwaves.removeAll(keepingCapacity: true)

        for (_, phantom) in enemyCasterRigs {
            phantom.rig.rootNode.isHidden = true
        }

        configureModeParameters()
        rebuildPlayableHeroIfNeeded()
        refreshVisualPreferencesInternal()

        playerPos = .zero
        playerFacing = SIMD2<Float>(0, 1)
        hp = maxHP
        invulnTimer = 0.8
        damageFlashTimer = 0
        dashActiveTimer = 0
        dashCooldown = 0
        flickerCooldown = 0
        shieldCooldown = 0
        runCyclePhase = 0

        elapsedTime = 0
        spawnTimer = 0.65
        score = 0
        skillsDodged = 0
        nearMissCount = 0
        hitsTaken = 0
        dodgedByHero.removeAll()
        hitByHero.removeAll()
        isGameOver = false
        lastUpdateTime = 0
        calloutTimer = 0

        playerRig.rootNode.position = SCNVector3(0, 0, 0)
        playerRig.rootNode.opacity = 1.0
        playerRig.modelPivot.eulerAngles = SCNVector3Zero
        playerRig.shieldDomeNode.isHidden = true
        aimArrowNode.isHidden = true
        aimLandingRingNode.isHidden = true

        lastOverheadHPKey = ""
        updatePlayerOverheadTexture()
        applyCameraPresetImmediately()

        publishedScore = -1
        publishedSeconds = -1
        publishedHP = -1
        publishedWave = -1
        publishedDodged = -1

        let mHP = maxHP
        let inf = infiniteHP
        let badge = mode.shortBadge
        DispatchQueue.main.async { [weak self] in
            guard let hud = self?.hudState else { return }
            hud.maxHP = mHP
            hud.infiniteHP = inf
            hud.isPausedByUser = false
            hud.gameOverSummary = nil
            hud.activeEnemyBanner = nil
            hud.calloutText = badge
            hud.liveDashCooldown = 0
            hud.liveFlickerCooldown = 0
            hud.liveShieldCooldown = 0
        }
        syncHUDIfNeeded(force: true)
    }

    private func refreshVisualPreferencesInternal() {
        scene.background.contents = settings.oledPureDark
            ? UIColor(red: 0.02, green: 0.03, blue: 0.06, alpha: 1.0)
            : UIColor(red: 0.05, green: 0.08, blue: 0.14, alpha: 1.0)
        Arena3DAssets.shared.updateGroundFloorTheme(in: worldRoot, oledPureDark: settings.oledPureDark)

        let showRing: Bool
        if case .customPractice(let cfg) = mode {
            showRing = cfg.showHitboxGuides
        } else {
            showRing = settings.showHitboxRing
        }
        playerRig?.hitboxRingNode.isHidden = !showRing
        rebuildPlayableHeroIfNeeded()
    }

    // MARK: - SceneKit Render Loop (60 / 45 / 120 FPS)

    func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
        inputLock.lock()
        let doRestart = pendingRestart
        pendingRestart = false
        let doTheme = pendingThemeRefresh
        pendingThemeRefresh = false
        let paused = isExternallyPaused
        let moveVec = inputMoveVector
        let aimPreview = inputAimPreview
        let cmds = pendingCommands
        pendingCommands.removeAll(keepingCapacity: true)
        inputLock.unlock()

        if doRestart {
            resetMatchInternal()
        }
        if doTheme {
            refreshVisualPreferencesInternal()
        }

        guard !isGameOver, !paused else {
            lastUpdateTime = time
            return
        }

        if lastUpdateTime == 0 {
            lastUpdateTime = time
            return
        }

        let rawDT = Float(time - lastUpdateTime)
        lastUpdateTime = time
        let dt = max(0.0001, min(rawDT, 1.0 / 20.0))

        elapsedTime += dt
        updateCooldowns(dt: dt)

        for cmd in cmds {
            switch cmd {
            case .dash(let dir): triggerDash(direction: dir)
            case .flicker(let dir): triggerFlicker(direction: dir)
            case .shield: triggerShield()
            }
        }

        updatePlayerAndCamera(dt: dt, moveVec: moveVec, aimPreview: aimPreview)
        updateEnemyCasterPhantoms(dt: dt)
        updateSpawner(dt: dt)
        updateHazards(dt: dt)
        updateShockwaves(dt: dt)

        if calloutTimer > 0 {
            calloutTimer -= dt
            if calloutTimer <= 0 {
                DispatchQueue.main.async { [weak self] in
                    self?.hudState?.calloutText = ""
                    self?.hudState?.activeEnemyBanner = nil
                }
            }
        }

        hudState?.liveDashCooldown = dashCooldown
        hudState?.liveFlickerCooldown = flickerCooldown
        hudState?.liveShieldCooldown = shieldCooldown
        syncHUDIfNeeded(force: false)
    }

    // MARK: - 3D Player Movement, Animation & MOBA Camera Follow

    private func updateCooldowns(dt: Float) {
        if dashCooldown > 0 { dashCooldown = max(0, dashCooldown - dt) }
        if flickerCooldown > 0 { flickerCooldown = max(0, flickerCooldown - dt) }
        if shieldCooldown > 0 { shieldCooldown = max(0, shieldCooldown - dt) }
        if invulnTimer > 0 { invulnTimer = max(0, invulnTimer - dt) }
        if damageFlashTimer > 0 { damageFlashTimer = max(0, damageFlashTimer - dt) }
    }

    private func updatePlayerAndCamera(
        dt: Float,
        moveVec: SIMD2<Float>,
        aimPreview: (kind: AimPreviewKind, dir: SIMD2<Float>)?
    ) {
        var isMoving = false

        if dashActiveTimer > 0 {
            dashActiveTimer = max(0, dashActiveTimer - dt)
            playerPos += dashDirection * (dashSpeed * dt)
            isMoving = true
        } else if CollisionMath.lengthSquared(moveVec) > 0.0025 {
            let mag = min(1.0, sqrt(CollisionMath.lengthSquared(moveVec)))
            let norm = CollisionMath.normalize(moveVec)
            playerFacing = norm
            playerPos += norm * (playerMoveSpeed * mag * dt)
            runCyclePhase += dt * 13.5 * mag
            isMoving = true
        }

        playerPos = CollisionMath.clampPoint(
            playerPos,
            minX: -halfWidthSim + playerHitRadius,
            maxX: halfWidthSim - playerHitRadius,
            minY: -halfDepthSim + playerHitRadius,
            maxY: halfDepthSim - playerHitRadius
        )

        let wx = playerPos.x * s
        let wz = playerPos.y * s
        let bobY: Float = isMoving ? abs(sin(runCyclePhase)) * 0.075 : 0
        playerRig.rootNode.position = SCNVector3(wx, 0, wz)
        playerRig.modelPivot.position = SCNVector3(0, bobY, 0)

        // Góc xoay 3D mượt theo hướng mặt tướng (+Z cục bộ hướng tới (facing.x, facing.y))
        let targetYaw = atan2(playerFacing.x, playerFacing.y)
        playerRig.modelPivot.eulerAngles.y = targetYaw

        // Nghiêng người về trước khi chạy hoặc nhào lộn/lướt mạnh khi dùng LƯỚT!
        if dashActiveTimer > 0 {
            if currentPlayableHeroID == "player_violet" {
                // Violet lộn nhào 360° về phía trước đúng chất Đạn Xuyên Thấu!
                let progress = 1.0 - (dashActiveTimer / dashDuration)
                playerRig.modelPivot.eulerAngles.x = progress * (.pi * 2.0)
            } else {
                playerRig.modelPivot.eulerAngles.x = 0.48
            }
        } else {
            playerRig.modelPivot.eulerAngles.x = isMoving ? 0.16 : 0.0
        }

        // Vòm cầu Băng Sương 3D & nhấp nháy khi trúng chiêu
        if invulnTimer > 0 {
            let shieldOn = shieldCooldown > (shieldMaxCooldown - shieldActiveDuration - 0.08)
            playerRig.shieldDomeNode.isHidden = !shieldOn
            if shieldOn {
                playerRig.shieldDomeNode.eulerAngles.y += dt * 2.5
            }
            if damageFlashTimer > 0 {
                playerRig.modelPivot.opacity = (Int(elapsedTime * 22) % 2 == 0) ? 0.32 : 1.0
            } else {
                playerRig.modelPivot.opacity = 1.0
            }
        } else {
            playerRig.shieldDomeNode.isHidden = true
            playerRig.modelPivot.opacity = 1.0
        }

        // Cập nhật mũi tên ngắm 3D dưới đất khi kéo giữ Tốc Biến / Lướt
        if let preview = aimPreview {
            let rangeSim: Float = (preview.kind == .flicker) ? flickerDistance : (dashSpeed * dashDuration)
            let dir = CollisionMath.lengthSquared(preview.dir) > 0.01
                ? CollisionMath.normalize(preview.dir)
                : playerFacing
            let destSim = CollisionMath.clampPoint(
                playerPos + dir * rangeSim,
                minX: -halfWidthSim + playerHitRadius,
                maxX: halfWidthSim - playerHitRadius,
                minY: -halfDepthSim + playerHitRadius,
                maxY: halfDepthSim - playerHitRadius
            )
            let delta = destSim - playerPos
            let lenWorld = max(0.2, sqrt(CollisionMath.lengthSquared(delta)) * s)

            aimArrowNode.isHidden = false
            aimArrowNode.position = SCNVector3(wx, 0.035, wz)
            aimArrowNode.eulerAngles.y = atan2(-delta.y, delta.x)
            aimArrowNode.scale = SCNVector3(lenWorld, 1.0, 1.0)

            aimLandingRingNode.isHidden = false
            aimLandingRingNode.position = SCNVector3(destSim.x * s, 0.038, destSim.y * s)
        } else {
            aimArrowNode.isHidden = true
            aimLandingRingNode.isHidden = true
        }

        // Camera 3D bám theo bước chân tướng mượt mà như Liên Quân Mobile
        let desiredCam: SIMD3<Float>
        let desiredPitch: Float
        switch settings.cameraPreset {
        case .mobaStandard:
            desiredCam = SIMD3<Float>(wx * 0.30, 11.4, 9.2 + wz * 0.22)
            desiredPitch = -0.90
        case .tacticalHigh:
            desiredCam = SIMD3<Float>(wx * 0.16, 14.0, 6.8 + wz * 0.14)
            desiredPitch = -1.12
        }
        let lerpFactor = min(1.0, dt * 6.5)
        currentCamPos += (desiredCam - currentCamPos) * lerpFactor
        cameraNode.position = SCNVector3(currentCamPos.x, currentCamPos.y, currentCamPos.z)
        cameraNode.eulerAngles.x = desiredPitch
    }

    private func updatePlayerOverheadTexture() {
        let hero = settings.selectedPlayableHero
        let key = "\(hero.id)_\(hp)_\(infiniteHP)"
        guard key != lastOverheadHPKey else { return }
        lastOverheadHPKey = key
        let img = HeroAvatarRenderer.shared.playerOverheadBar(hero: hero, hp: hp, maxHP: maxHP, infiniteHP: infiniteHP)
        playerRig.overheadPlane.firstMaterial?.diffuse.contents = img
    }

    // MARK: - Player Defensive Skills (3D)

    private func triggerDash(direction: SIMD2<Float>) {
        guard dashCooldown <= 0 else { return }
        let dir = CollisionMath.lengthSquared(direction) > 0.01 ? CollisionMath.normalize(direction) : playerFacing
        dashDirection = dir
        playerFacing = dir
        dashActiveTimer = dashDuration
        dashCooldown = dashMaxCooldown

        spawnShockwave3D(at: playerPos, color: settings.selectedPlayableHero.primaryColor.uiColor, startRadius: 0.3, endRadius: 1.05, duration: 0.22)
        SoundEngine.shared.play(.dash, enabled: settings.soundEnabled)
        triggerLightHaptic()
    }

    private func triggerFlicker(direction: SIMD2<Float>) {
        guard flickerCooldown <= 0 else { return }
        let dir = CollisionMath.lengthSquared(direction) > 0.01 ? CollisionMath.normalize(direction) : playerFacing
        playerFacing = dir
        let oldPos = playerPos

        let dest = CollisionMath.clampPoint(
            playerPos + dir * flickerDistance,
            minX: -halfWidthSim + playerHitRadius,
            maxX: halfWidthSim - playerHitRadius,
            minY: -halfDepthSim + playerHitRadius,
            maxY: halfDepthSim - playerHitRadius
        )
        playerPos = dest
        flickerCooldown = flickerMaxCooldown
        invulnTimer = max(invulnTimer, 0.08)

        let gold = UIColor(red: 1.0, green: 0.85, blue: 0.26, alpha: 1.0)
        spawnShockwave3D(at: oldPos, color: gold, startRadius: 0.55, endRadius: 0.15, duration: 0.18)
        spawnShockwave3D(at: dest, color: gold, startRadius: 0.25, endRadius: 1.25, duration: 0.25)
        SoundEngine.shared.play(.flicker, enabled: settings.soundEnabled)
        triggerLightHaptic()
    }

    private func triggerShield() {
        guard shieldCooldown <= 0 else { return }
        shieldCooldown = shieldMaxCooldown
        invulnTimer = max(invulnTimer, shieldActiveDuration)
        playerRig.shieldDomeNode.isHidden = false

        spawnShockwave3D(at: playerPos, color: UIColor(red: 1.0, green: 0.88, blue: 0.35, alpha: 1.0), startRadius: 0.35, endRadius: 1.35, duration: 0.28)
        SoundEngine.shared.play(.purify, enabled: settings.soundEnabled)
        triggerLightHaptic()
    }

    // MARK: - 3D Enemy Hero Caster Phantoms on Arena Edge

    private func presentEnemyCasterPhantom(def: HeroSkillDefinition, castOriginSim: SIMD2<Float>, aimTargetSim: SIMD2<Float>, duration: Float) {
        guard settings.showEnemyCasterModels else { return }

        var entry: ActiveCasterPhantom
        if let existing = enemyCasterRigs[def.id] {
            entry = existing
        } else {
            let rig = Arena3DAssets.shared.buildEnemyCasterRig(enemy: def)
            worldRoot.addChildNode(rig.rootNode)
            entry = ActiveCasterPhantom(rig: rig, remainingTime: 0, lungePhase: 0)
        }

        let dir = CollisionMath.normalize(aimTargetSim - castOriginSim)
        entry.rig.rootNode.position = SCNVector3(castOriginSim.x * s, 0, castOriginSim.y * s)
        entry.rig.modelPivot.eulerAngles.y = atan2(dir.x, dir.y)
        entry.rig.modelPivot.eulerAngles.x = -0.18 // Ngả người ra sau gồng chiêu rồi vung tay về trước!
        entry.rig.rootNode.opacity = 0.96
        entry.rig.rootNode.isHidden = false
        entry.remainingTime = duration + 0.42
        entry.lungePhase = 0
        enemyCasterRigs[def.id] = entry
    }

    private func updateEnemyCasterPhantoms(dt: Float) {
        for (key, var entry) in enemyCasterRigs {
            guard !entry.rig.rootNode.isHidden else { continue }
            entry.remainingTime -= dt
            entry.lungePhase += dt * 4.5
            entry.rig.modelPivot.eulerAngles.x = min(0.28, -0.18 + entry.lungePhase * 0.24)

            if entry.remainingTime <= 0 {
                entry.rig.rootNode.isHidden = true
            } else if entry.remainingTime < 0.28 {
                entry.rig.rootNode.opacity = CGFloat(entry.remainingTime / 0.28)
            }
            enemyCasterRigs[key] = entry
        }
    }

    // MARK: - Spawner & 16 Hero 3D Skillshot Builder

    private func currentWaveLevel() -> Int {
        max(1, Int(elapsedTime / 15.0) + 1)
    }

    private func updateSpawner(dt: Float) {
        spawnTimer -= dt
        guard spawnTimer <= 0 else { return }

        let wave = currentWaveLevel()
        let diffScale: Float
        switch mode {
        case .customPractice:
            diffScale = speedMultiplier
            spawnTimer = max(0.55, 1.18 / max(0.6, speedMultiplier))
        case .endless, .dailyChallenge:
            diffScale = min(1.42, speedMultiplier + Float(wave - 1) * 0.06)
            let baseInterval = max(0.48, 1.25 - Float(wave - 1) * 0.09)
            let jitter = rng.nextFloat(in: -0.10...0.10)
            spawnTimer = max(0.40, baseInterval + jitter)
        }

        let eligible: [HeroSkillDefinition]
        if case .customPractice = mode {
            eligible = heroPool
        } else {
            let maxTier = wave == 1 ? 2 : 3
            let filtered = heroPool.filter { $0.difficultyTier <= maxTier }
            eligible = filtered.isEmpty ? heroPool : filtered
        }

        let hero = eligible[rng.nextInt(upperBound: eligible.count)]
        spawnSkill3D(hero, speedScale: diffScale, moveLead: inputMoveVector)

        if case .customPractice = mode { return }
        if wave >= 4 && hazards.count < 12 && rng.nextFloat(in: 0...1) < min(0.34, Float(wave - 3) * 0.08) {
            let second = eligible[rng.nextInt(upperBound: eligible.count)]
            spawnSkill3D(second, speedScale: diffScale, moveLead: inputMoveVector)
        }
    }

    private func randomPerimeterPoint() -> SIMD2<Float> {
        let margin: Float = 14
        let minX = -halfWidthSim - margin
        let maxX = halfWidthSim + margin
        let minZ = -halfDepthSim - margin
        let maxZ = halfDepthSim + margin

        let edge = rng.nextInt(upperBound: 4)
        switch edge {
        case 0: return SIMD2<Float>(rng.nextFloat(in: minX...maxX), minZ) // Cạnh trên màn hình (-Z)
        case 1: return SIMD2<Float>(rng.nextFloat(in: minX...maxX), maxZ) // Cạnh dưới màn hình (+Z)
        case 2: return SIMD2<Float>(minX, rng.nextFloat(in: minZ...maxZ)) // Cạnh trái (-X)
        default: return SIMD2<Float>(maxX, rng.nextFloat(in: minZ...maxZ)) // Cạnh phải (+X)
        }
    }

    private func spawnSkill3D(_ def: HeroSkillDefinition, speedScale: Float, moveLead: SIMD2<Float>) {
        let color = def.color.uiColor
        let tele = max(0.25, def.telegraphDuration / (0.85 + 0.15 * speedScale))
        let spd = def.projectileSpeed * speedScale

        let lead = moveLead * rng.nextFloat(in: 14...48)
        let targetEstimate = CollisionMath.clampPoint(
            playerPos + lead,
            minX: -halfWidthSim + 28,
            maxX: halfWidthSim - 28,
            minY: -halfDepthSim + 28,
            maxY: halfDepthSim - 28
        )

        let casterOrigin = randomPerimeterPoint()
        presentEnemyCasterPhantom(def: def, castOriginSim: casterOrigin, aimTargetSim: targetEstimate, duration: tele)

        switch def.pattern {
        case .linearShot:
            let dir = CollisionMath.normalize(targetEstimate - casterOrigin)
            let style: Projectile3DStyle = (def.id == "raz_fireball") ? .orb : .bolt
            spawnLinearHazard3D(def: def, origin: casterOrigin, dir: dir, speed: spd, telegraph: tele, color: color, style: style, countsScore: true)

        case .sniperLock:
            let dir = CollisionMath.normalize(playerPos - casterOrigin)
            let beamLenWorld = Float(hypot(halfWidthSim * 2.3, halfDepthSim * 2.3)) * s
            let beam = acquireTintedBeam(lengthWorld: beamLenWorld, widthWorld: 0.14, color: color, opacity: 0.80)
            beam.position = SCNVector3(casterOrigin.x * s, 0.04, casterOrigin.y * s)
            beam.eulerAngles.y = atan2(-dir.y, dir.x)

            hazards.append(ActiveHazard3D(
                heroID: def.id,
                heroName: def.heroName,
                baseScore: def.baseScore,
                color: color,
                hitRadius: def.hitRadius,
                speed: spd,
                telegraphDuration: tele,
                countsTowardScore: true,
                projectileStyle: .bolt,
                origin: casterOrigin,
                position: casterOrigin,
                previousPosition: casterOrigin,
                direction: dir,
                behavior: .sniper(lockRatio: 0.62, locked: false),
                telegraphNode: beam
            ))
            SoundEngine.shared.play(.warning, enabled: settings.soundEnabled)

        case .boomerang:
            let dir = CollisionMath.normalize(targetEstimate - casterOrigin)
            let maxDist = min(halfWidthSim * 1.45, simd_distance(casterOrigin, targetEstimate) + 125)
            let beam = acquireTintedBeam(lengthWorld: maxDist * s, widthWorld: def.hitRadius * 1.5 * s, color: color, opacity: 0.34)
            beam.position = SCNVector3(casterOrigin.x * s, 0.03, casterOrigin.y * s)
            beam.eulerAngles.y = atan2(-dir.y, dir.x)

            hazards.append(ActiveHazard3D(
                heroID: def.id,
                heroName: def.heroName,
                baseScore: def.baseScore,
                color: color,
                hitRadius: def.hitRadius,
                speed: spd,
                telegraphDuration: tele,
                countsTowardScore: true,
                projectileStyle: .crescent,
                origin: casterOrigin,
                position: casterOrigin,
                previousPosition: casterOrigin,
                direction: dir,
                behavior: .boomerang(maxDistance: maxDist, returning: false, pauseTimer: 0),
                telegraphNode: beam
            ))

        case .multiFan:
            let centerDir = CollisionMath.normalize(targetEstimate - casterOrigin)
            let baseAngle = atan2(centerDir.y, centerDir.x)
            let spread: Float = (def.id == "natalya_bolts") ? 0.14 : 0.25
            for (idx, dAngle) in [Float(-spread), 0, spread].enumerated() {
                let a = baseAngle + dAngle
                let dir = SIMD2<Float>(cos(a), sin(a))
                spawnLinearHazard3D(def: def, origin: casterOrigin, dir: dir, speed: spd, telegraph: tele, color: color, style: .bolt, countsScore: idx == 1)
            }

        case .delayedCircle, .pulseOrb:
            let dropPos = (def.id == "ilumia_global") ? playerPos : targetEstimate
            spawnDelayedAoE3D(def: def, center: dropPos, radiusSim: def.hitRadius, telegraph: tele, color: color, countsScore: true)

        case .mortarChain:
            let moveDir = CollisionMath.lengthSquared(moveLead) > 0.04 ? CollisionMath.normalize(moveLead) : playerFacing
            let spacing: Float = 72
            for step in 0..<3 {
                let pos = CollisionMath.clampPoint(
                    playerPos + moveDir * (Float(step) * spacing),
                    minX: -halfWidthSim + def.hitRadius,
                    maxX: halfWidthSim - def.hitRadius,
                    minY: -halfDepthSim + def.hitRadius,
                    maxY: halfDepthSim - def.hitRadius
                )
                spawnDelayedAoE3D(def: def, center: pos, radiusSim: def.hitRadius, telegraph: tele + Float(step) * 0.24, color: color, countsScore: step == 2)
            }

        case .explosiveOrb:
            let dir = CollisionMath.normalize(targetEstimate - casterOrigin)
            let diameterWorld = def.hitRadius * 2 * s
            let ring = acquireTintedCircle(from: ringTelegraphPool, diameterWorld: diameterWorld, color: color, opacity: 0.72)
            ring.position = SCNVector3(targetEstimate.x * s, 0.032, targetEstimate.y * s)

            hazards.append(ActiveHazard3D(
                heroID: def.id,
                heroName: def.heroName,
                baseScore: def.baseScore,
                color: color,
                hitRadius: 15,
                speed: spd,
                telegraphDuration: tele,
                countsTowardScore: true,
                projectileStyle: .orb,
                origin: casterOrigin,
                position: casterOrigin,
                previousPosition: casterOrigin,
                direction: dir,
                behavior: .explosiveOrb(targetPos: targetEstimate, splashRadius: def.hitRadius, detonated: false, blastTimer: 0),
                telegraphNode: ring
            ))

        case .corridorSweep:
            let dir = CollisionMath.normalize(targetEstimate - casterOrigin)
            let lenSim = Float(hypot(halfWidthSim * 2.1, halfDepthSim * 2.1))
            let halfW = def.hitRadius

            let outline = acquireTintedBeam(lengthWorld: lenSim * s, widthWorld: halfW * 2 * s, color: color, opacity: 0.36)
            outline.position = SCNVector3(casterOrigin.x * s, 0.03, casterOrigin.y * s)
            outline.eulerAngles.y = atan2(-dir.y, dir.x)

            let innerFill = acquireTintedBeam(lengthWorld: lenSim * s, widthWorld: 0.08, color: color, opacity: 0.65)
            innerFill.position = SCNVector3(casterOrigin.x * s, 0.034, casterOrigin.y * s)
            innerFill.eulerAngles.y = atan2(-dir.y, dir.x)

            hazards.append(ActiveHazard3D(
                heroID: def.id,
                heroName: def.heroName,
                baseScore: def.baseScore,
                color: color,
                hitRadius: halfW,
                speed: 0,
                telegraphDuration: tele,
                countsTowardScore: true,
                projectileStyle: .crescent,
                origin: casterOrigin,
                position: casterOrigin,
                previousPosition: casterOrigin,
                direction: dir,
                behavior: .corridor(length: lenSim, halfWidth: halfW, blastDuration: 0.20),
                telegraphNode: outline,
                fillNode: innerFill
            ))

        case .twinScissorArc:
            let focal = targetEstimate
            let axis = focal - casterOrigin
            let dist = max(140, sqrt(CollisionMath.lengthSquared(axis)))
            let dir = CollisionMath.normalize(axis)
            let perp = SIMD2<Float>(-dir.y, dir.x)
            let mid = (casterOrigin + focal) * 0.5
            let bow: Float = min(135, dist * 0.44)
            let travelTime = max(0.42, (dist * 1.18) / max(260, spd))

            let focusRing = acquireTintedCircle(from: ringTelegraphPool, diameterWorld: 1.45, color: color, opacity: 0.92)
            focusRing.position = SCNVector3(focal.x * s, 0.035, focal.y * s)

            for (idx, side) in [Float(-1), Float(1)].enumerated() {
                let cp = mid + perp * (bow * side)
                hazards.append(ActiveHazard3D(
                    heroID: def.id,
                    heroName: def.heroName,
                    baseScore: def.baseScore,
                    color: color,
                    hitRadius: def.hitRadius,
                    speed: spd,
                    telegraphDuration: tele,
                    countsTowardScore: idx == 0,
                    projectileStyle: .crescent,
                    origin: casterOrigin,
                    position: casterOrigin,
                    previousPosition: casterOrigin,
                    direction: dir,
                    behavior: .bezierArc(p0: casterOrigin, p1: cp, p2: focal, travelDuration: travelTime, elapsedTravel: 0),
                    telegraphNode: idx == 0 ? focusRing : nil
                ))
            }
        }
    }

    private func spawnLinearHazard3D(
        def: HeroSkillDefinition,
        origin: SIMD2<Float>,
        dir: SIMD2<Float>,
        speed: Float,
        telegraph: Float,
        color: UIColor,
        style: Projectile3DStyle,
        countsScore: Bool
    ) {
        let lenWorld = Float(hypot(halfWidthSim * 2.2, halfDepthSim * 2.2)) * s
        let beam = acquireTintedBeam(lengthWorld: lenWorld, widthWorld: def.hitRadius * 1.4 * s, color: color, opacity: 0.30)
        beam.position = SCNVector3(origin.x * s, 0.028, origin.y * s)
        beam.eulerAngles.y = atan2(-dir.y, dir.x)

        hazards.append(ActiveHazard3D(
            heroID: def.id,
            heroName: def.heroName,
            baseScore: def.baseScore,
            color: color,
            hitRadius: def.hitRadius,
            speed: speed,
            telegraphDuration: telegraph,
            countsTowardScore: countsScore,
            projectileStyle: style,
            origin: origin,
            position: origin,
            previousPosition: origin,
            direction: dir,
            behavior: .linear,
            telegraphNode: beam
        ))
    }

    private func spawnDelayedAoE3D(
        def: HeroSkillDefinition,
        center: SIMD2<Float>,
        radiusSim: Float,
        telegraph: Float,
        color: UIColor,
        countsScore: Bool
    ) {
        let diameterWorld = radiusSim * 2 * s
        let ring = acquireTintedCircle(from: ringTelegraphPool, diameterWorld: diameterWorld, color: color, opacity: 0.90)
        ring.position = SCNVector3(center.x * s, 0.032, center.y * s)

        let fill = acquireTintedCircle(from: fillCirclePool, diameterWorld: 0.08, color: color, opacity: 0.46)
        fill.position = SCNVector3(center.x * s, 0.028, center.y * s)

        hazards.append(ActiveHazard3D(
            heroID: def.id,
            heroName: def.heroName,
            baseScore: def.baseScore,
            color: color,
            hitRadius: radiusSim,
            speed: 0,
            telegraphDuration: telegraph,
            countsTowardScore: countsScore,
            projectileStyle: .orb,
            origin: center,
            position: center,
            previousPosition: center,
            direction: SIMD2<Float>(0, 1),
            behavior: .delayedAoE(blastDuration: 0.22),
            telegraphNode: ring,
            fillNode: fill
        ))
    }

    // MARK: - 3D Hazard Update & SIMD Collision

    private func updateHazards(dt: Float) {
        let outX = halfWidthSim + 90
        let outZ = halfDepthSim + 90

        for i in stride(from: hazards.count - 1, through: 0, by: -1) {
            var h = hazards[i]
            h.phaseTimer += dt

            switch h.phase {
            case .telegraph:
                let progress = min(1.0, h.phaseTimer / max(0.05, h.telegraphDuration))
                switch h.behavior {
                case .sniper(let lockRatio, let locked):
                    if !locked && progress < lockRatio {
                        let desired = CollisionMath.normalize(playerPos - h.origin)
                        h.direction = CollisionMath.normalize(h.direction + (desired - h.direction) * min(1, dt * 6.5))
                        h.telegraphNode?.eulerAngles.y = atan2(-h.direction.y, h.direction.x)
                    } else if !locked {
                        h.behavior = .sniper(lockRatio: lockRatio, locked: true)
                        h.telegraphNode?.scale.z = 0.26
                        h.telegraphNode?.opacity = 1.0
                    }
                case .delayedAoE:
                    let d = max(0.08, h.hitRadius * 2 * s * progress)
                    h.fillNode?.scale = SCNVector3(d, 1, d)
                case .corridor(_, let halfWidth, _):
                    h.fillNode?.scale.z = max(0.06, halfWidth * 2 * s * progress)
                default:
                    h.telegraphNode?.opacity = CGFloat(0.28 + 0.42 * progress)
                }

                if h.phaseTimer >= h.telegraphDuration {
                    activateHazard3D(&h)
                }

            case .active:
                h.previousPosition = h.position

                switch h.behavior {
                case .linear, .sniper:
                    h.position += h.direction * (h.speed * dt)
                    h.projectileNode?.position = SCNVector3(h.position.x * s, 0.56, h.position.y * s)

                    let distSq = CollisionMath.distanceSquaredPointToSegment(point: playerPos, segA: h.previousPosition, segB: h.position)
                    evaluateHitOrNearMiss(&h, distanceSquared: distSq, hitThreshold: playerHitRadius + h.hitRadius)

                    if abs(h.position.x) > outX || abs(h.position.y) > outZ {
                        h.phase = .finished
                    }

                case .boomerang(let maxDist, let returning, var pauseTimer):
                    if pauseTimer > 0 {
                        pauseTimer -= dt
                        h.behavior = .boomerang(maxDistance: maxDist, returning: returning, pauseTimer: pauseTimer)
                    } else {
                        let moveDir = returning ? -h.direction : h.direction
                        h.position += moveDir * (h.speed * dt)
                        h.projectileNode?.position = SCNVector3(h.position.x * s, 0.58, h.position.y * s)
                        h.projectileNode?.eulerAngles.y += dt * 12.0

                        if !returning && simd_distance(h.origin, h.position) >= maxDist {
                            h.behavior = .boomerang(maxDistance: maxDist, returning: true, pauseTimer: 0.10)
                        } else if returning && simd_distance(h.origin, h.position) <= 18 {
                            h.phase = .finished
                        }
                    }

                    let distSq = CollisionMath.distanceSquaredPointToSegment(point: playerPos, segA: h.previousPosition, segB: h.position)
                    evaluateHitOrNearMiss(&h, distanceSquared: distSq, hitThreshold: playerHitRadius + h.hitRadius)

                case .explosiveOrb(let targetPos, let splashRadius, let detonated, var blastTimer):
                    if !detonated {
                        let toTarget = targetPos - h.position
                        let distToTarget = sqrt(CollisionMath.lengthSquared(toTarget))
                        let step = h.speed * dt
                        if distToTarget <= step {
                            h.position = targetPos
                            h.behavior = .explosiveOrb(targetPos: targetPos, splashRadius: splashRadius, detonated: true, blastTimer: 0.22)
                            orbProjectilePool.release(h.projectileNode)
                            h.projectileNode = nil

                            // Dựng trụ năng lượng 3D trồi lên tại tâm nổ!
                            let pillar = acquireTintedEruption(radiusWorld: splashRadius * s, color: h.color)
                            pillar.position = SCNVector3(targetPos.x * s, 0, targetPos.y * s)
                            h.eruptionNode = pillar
                            spawnShockwave3D(at: targetPos, color: h.color, startRadius: 0.35, endRadius: splashRadius * s * 1.15, duration: 0.24)
                        } else {
                            h.position += h.direction * step
                            h.projectileNode?.position = SCNVector3(h.position.x * s, 0.60, h.position.y * s)
                            let distSq = CollisionMath.distanceSquaredPointToSegment(point: playerPos, segA: h.previousPosition, segB: h.position)
                            evaluateHitOrNearMiss(&h, distanceSquared: distSq, hitThreshold: playerHitRadius + h.hitRadius)
                        }
                    } else {
                        blastTimer -= dt
                        h.behavior = .explosiveOrb(targetPos: targetPos, splashRadius: splashRadius, detonated: true, blastTimer: blastTimer)
                        h.eruptionNode?.opacity = CGFloat(max(0, blastTimer / 0.22))
                        let distSq = CollisionMath.distanceSquared(playerPos, targetPos)
                        evaluateHitOrNearMiss(&h, distanceSquared: distSq, hitThreshold: playerHitRadius + splashRadius)
                        if blastTimer <= 0 {
                            h.phase = .finished
                        }
                    }

                case .delayedAoE(let blastDuration):
                    let remainRatio = max(0, 1.0 - h.phaseTimer / max(0.05, blastDuration))
                    h.eruptionNode?.opacity = CGFloat(remainRatio)
                    let distSq = CollisionMath.distanceSquared(playerPos, h.position)
                    evaluateHitOrNearMiss(&h, distanceSquared: distSq, hitThreshold: playerHitRadius + h.hitRadius)
                    if h.phaseTimer >= blastDuration {
                        h.phase = .finished
                    }

                case .corridor(let length, let halfWidth, let blastDuration):
                    let hit = CollisionMath.circleIntersectsOrientedCorridor(
                        center: playerPos,
                        radius: playerHitRadius,
                        origin: h.origin,
                        unitDir: h.direction,
                        length: length,
                        halfWidth: halfWidth
                    )
                    if hit {
                        registerPlayerHit(&h)
                    } else {
                        let near = CollisionMath.circleIntersectsOrientedCorridor(
                            center: playerPos,
                            radius: playerHitRadius + 16,
                            origin: h.origin,
                            unitDir: h.direction,
                            length: length,
                            halfWidth: halfWidth
                        )
                        if near { h.triggeredNearMiss = true }
                    }
                    if h.phaseTimer >= blastDuration {
                        h.phase = .finished
                    }

                case .bezierArc(let p0, let p1, let p2, let travelDuration, var elapsedTravel):
                    elapsedTravel += dt
                    let t = min(1.0, elapsedTravel / max(0.1, travelDuration))
                    h.position = CollisionMath.quadraticBezier(p0: p0, p1: p1, p2: p2, t: t)
                    let tangent = CollisionMath.quadraticBezierTangent(p0: p0, p1: p1, p2: p2, t: t)
                    h.projectileNode?.position = SCNVector3(h.position.x * s, 0.58, h.position.y * s)
                    h.projectileNode?.eulerAngles.y = atan2(tangent.x, tangent.y)
                    h.behavior = .bezierArc(p0: p0, p1: p1, p2: p2, travelDuration: travelDuration, elapsedTravel: elapsedTravel)

                    let distSq = CollisionMath.distanceSquaredPointToSegment(point: playerPos, segA: h.previousPosition, segB: h.position)
                    evaluateHitOrNearMiss(&h, distanceSquared: distSq, hitThreshold: playerHitRadius + h.hitRadius)

                    if t >= 1.0 {
                        spawnShockwave3D(at: p2, color: h.color, startRadius: 0.25, endRadius: 0.95, duration: 0.20)
                        h.phase = .finished
                    }
                }

            case .finished:
                break
            }

            if h.phase == .finished {
                completeHazard(h)
                hazards.remove(at: i)
            } else {
                hazards[i] = h
            }
        }
    }

    private func activateHazard3D(_ h: inout ActiveHazard3D) {
        h.phase = .active
        h.phaseTimer = 0
        h.previousPosition = h.position

        switch h.behavior {
        case .linear, .sniper:
            beamTelegraphPool.release(h.telegraphNode)
            h.telegraphNode = nil

            let node: SCNNode
            if h.projectileStyle == .orb {
                node = acquireTintedProjectile(from: orbProjectilePool, scale: max(0.85, h.hitRadius / 16.0), color: h.color)
            } else {
                node = acquireTintedProjectile(from: boltProjectilePool, scale: max(0.85, h.hitRadius / 15.0), color: h.color)
            }
            node.position = SCNVector3(h.position.x * s, 0.56, h.position.y * s)
            node.eulerAngles.y = atan2(h.direction.x, h.direction.y)
            h.projectileNode = node

        case .boomerang:
            beamTelegraphPool.release(h.telegraphNode)
            h.telegraphNode = nil
            let node = acquireTintedProjectile(from: crescentProjectilePool, scale: 1.15, color: h.color)
            node.position = SCNVector3(h.position.x * s, 0.58, h.position.y * s)
            h.projectileNode = node

        case .explosiveOrb:
            let node = acquireTintedProjectile(from: orbProjectilePool, scale: 1.05, color: h.color)
            node.position = SCNVector3(h.position.x * s, 0.60, h.position.y * s)
            h.projectileNode = node

        case .delayedAoE:
            let d = h.hitRadius * 2 * s
            h.fillNode?.scale = SCNVector3(d, 1, d)
            h.fillNode?.opacity = 0.90
            let pillar = acquireTintedEruption(radiusWorld: h.hitRadius * s, color: h.color)
            pillar.position = SCNVector3(h.position.x * s, 0, h.position.y * s)
            h.eruptionNode = pillar
            spawnShockwave3D(at: h.position, color: h.color, startRadius: 0.4, endRadius: h.hitRadius * s * 1.12, duration: 0.22)

        case .corridor(_, let halfWidth, _):
            h.telegraphNode?.opacity = 0.96
            h.fillNode?.scale.z = halfWidth * 2 * s
            h.fillNode?.opacity = 0.95

        case .bezierArc:
            ringTelegraphPool.release(h.telegraphNode)
            h.telegraphNode = nil
            let node = acquireTintedProjectile(from: crescentProjectilePool, scale: 1.12, color: h.color)
            node.position = SCNVector3(h.position.x * s, 0.58, h.position.y * s)
            h.projectileNode = node
        }
    }

    // MARK: - Pooled 3D Node Tinting Helpers

    private func acquireTintedCircle(from pool: Node3DPool, diameterWorld: Float, color: UIColor, opacity: CGFloat) -> SCNNode {
        let holder = pool.acquire()
        holder.scale = SCNVector3(diameterWorld, 1.0, diameterWorld)
        holder.opacity = opacity
        holder.childNodes.first?.geometry?.firstMaterial?.multiply.contents = color
        return holder
    }

    private func acquireTintedBeam(lengthWorld: Float, widthWorld: Float, color: UIColor, opacity: CGFloat) -> SCNNode {
        let holder = beamTelegraphPool.acquire()
        holder.scale = SCNVector3(lengthWorld, 1.0, max(0.05, widthWorld))
        holder.opacity = opacity
        holder.childNodes.first?.geometry?.firstMaterial?.multiply.contents = color
        return holder
    }

    private func acquireTintedProjectile(from pool: Node3DPool, scale: Float, color: UIColor) -> SCNNode {
        let node = pool.acquire()
        node.scale = SCNVector3(scale, scale, scale)
        if let tintTarget = node.childNode(withName: "tint", recursively: false) {
            tintTarget.geometry?.firstMaterial?.diffuse.contents = color
        }
        return node
    }

    private func acquireTintedEruption(radiusWorld: Float, color: UIColor) -> SCNNode {
        let node = eruptionPillarPool.acquire()
        let scaleXZ = max(0.4, radiusWorld / 0.48)
        node.scale = SCNVector3(scaleXZ, 1.0, scaleXZ)
        node.opacity = 0.85
        if let cyl = node.childNode(withName: "tint", recursively: false) {
            cyl.geometry?.firstMaterial?.diffuse.contents = color.withAlphaComponent(0.68)
        }
        return node
    }

    private func spawnShockwave3D(at posSim: SIMD2<Float>, color: UIColor, startRadius: Float, endRadius: Float, duration: Float) {
        let cap = thermal.allowSecondaryEffects ? 10 : 4
        guard activeShockwaves.count < cap else { return }
        let node = shockwaveTorusPool.acquire()
        node.position = SCNVector3(posSim.x * s, 0.06, posSim.y * s)
        let s0 = max(0.1, startRadius * 2.0)
        node.scale = SCNVector3(s0, 1.0, s0)
        node.geometry?.firstMaterial?.diffuse.contents = color
        activeShockwaves.append((node, 0, duration, s0, max(0.2, endRadius * 2.0)))
    }

    private func updateShockwaves(dt: Float) {
        for i in stride(from: activeShockwaves.count - 1, through: 0, by: -1) {
            var sw = activeShockwaves[i]
            sw.elapsed += dt
            let t = min(1.0, sw.elapsed / max(0.05, sw.duration))
            let sc = sw.startScale + (sw.endScale - sw.startScale) * t
            sw.node.scale = SCNVector3(sc, 1.0, sc)
            sw.node.opacity = CGFloat(1.0 - t)
            if sw.elapsed >= sw.duration {
                shockwaveTorusPool.release(sw.node)
                activeShockwaves.remove(at: i)
            } else {
                activeShockwaves[i] = sw
            }
        }
    }

    private func releaseHazardNodes(_ h: ActiveHazard3D) {
        switch h.projectileStyle {
        case .bolt: boltProjectilePool.release(h.projectileNode)
        case .orb: orbProjectilePool.release(h.projectileNode)
        case .crescent: crescentProjectilePool.release(h.projectileNode)
        }

        switch h.behavior {
        case .delayedAoE:
            ringTelegraphPool.release(h.telegraphNode)
            fillCirclePool.release(h.fillNode)
        case .explosiveOrb:
            ringTelegraphPool.release(h.telegraphNode)
        case .bezierArc:
            ringTelegraphPool.release(h.telegraphNode)
        case .corridor:
            beamTelegraphPool.release(h.telegraphNode)
            beamTelegraphPool.release(h.fillNode)
        default:
            beamTelegraphPool.release(h.telegraphNode)
        }
        eruptionPillarPool.release(h.eruptionNode)
    }

    // MARK: - Hit / Near-Miss / Game Over

    private func evaluateHitOrNearMiss(_ h: inout ActiveHazard3D, distanceSquared: Float, hitThreshold: Float) {
        if distanceSquared <= hitThreshold * hitThreshold {
            registerPlayerHit(&h)
        } else {
            let nearThreshold = hitThreshold + 16.0
            if distanceSquared <= nearThreshold * nearThreshold {
                h.triggeredNearMiss = true
            }
        }
    }

    private func registerPlayerHit(_ h: inout ActiveHazard3D) {
        guard !h.hasHitPlayer else { return }
        h.hasHitPlayer = true

        if invulnTimer > 0 {
            h.triggeredNearMiss = true
            return
        }

        hitsTaken += 1
        hitByHero[h.heroID, default: 0] += 1
        invulnTimer = 0.95
        damageFlashTimer = 0.95

        SoundEngine.shared.play(.hit, enabled: settings.soundEnabled)
        triggerHeavyHaptic()
        spawnShockwave3D(at: playerPos, color: UIColor(red: 1.0, green: 0.24, blue: 0.28, alpha: 1.0), startRadius: 0.3, endRadius: 1.5, duration: 0.28)
        showCallout(text: "Trúng \(h.heroName)!", heroID: h.heroID)

        if !infiniteHP {
            hp = max(0, hp - 1)
            updatePlayerOverheadTexture()
            if hp == 0 {
                finishMatch()
            }
        }
    }

    private func completeHazard(_ h: ActiveHazard3D) {
        releaseHazardNodes(h)

        guard !isGameOver, h.countsTowardScore, !h.hasHitPlayer else { return }
        skillsDodged += 1
        dodgedByHero[h.heroID, default: 0] += 1

        var earned = h.baseScore
        if h.triggeredNearMiss {
            nearMissCount += 1
            earned += 20
            SoundEngine.shared.play(.nearMiss, enabled: settings.soundEnabled)
            if thermal.allowSecondaryEffects {
                spawnShockwave3D(at: playerPos, color: UIColor(red: 1.0, green: 0.90, blue: 0.30, alpha: 1.0), startRadius: 0.35, endRadius: 0.95, duration: 0.20)
            }
            showCallout(text: "Né sát nút \(h.heroName)! +20", heroID: h.heroID)
        }
        score += earned
    }

    private func finishMatch() {
        isGameOver = true
        aimArrowNode.isHidden = true
        aimLandingRingNode.isHidden = true

        let survived = Int(elapsedTime)
        let finalScore = score + survived * 5
        score = finalScore

        let isNewRecord = scoreStore.recordRun(
            mode: mode,
            score: finalScore,
            survivedSeconds: survived,
            skillsDodged: skillsDodged,
            dodgedByHero: dodgedByHero,
            hitByHero: hitByHero
        )

        let summary = RunSummary(
            mode: mode,
            score: finalScore,
            survivedSeconds: survived,
            skillsDodged: skillsDodged,
            nearMissCount: nearMissCount,
            hitsTaken: hitsTaken,
            isNewRecord: isNewRecord,
            dodgedByHero: dodgedByHero,
            hitByHero: hitByHero
        )

        syncHUDIfNeeded(force: true)
        DispatchQueue.main.async { [weak self] in
            self?.hudState?.gameOverSummary = summary
        }
    }

    private func showCallout(text: String, heroID: String?) {
        calloutTimer = 1.25
        let def = heroID.flatMap(HeroSkillDefinition.byID)
        DispatchQueue.main.async { [weak self] in
            self?.hudState?.calloutText = text
            self?.hudState?.activeEnemyBanner = def
        }
    }

    private func syncHUDIfNeeded(force: Bool) {
        let secs = Int(elapsedTime)
        let wave = currentWaveLevel()
        let liveScore = score + secs * 5

        let changed = force
            || liveScore != publishedScore
            || secs != publishedSeconds
            || hp != publishedHP
            || wave != publishedWave
            || skillsDodged != publishedDodged

        guard changed else { return }

        publishedScore = liveScore
        publishedSeconds = secs
        publishedHP = hp
        publishedWave = wave
        publishedDodged = skillsDodged

        let nearMiss = nearMissCount
        let currentHP = hp
        let currentDodged = skillsDodged
        DispatchQueue.main.async { [weak self] in
            guard let hud = self?.hudState else { return }
            hud.score = liveScore
            hud.elapsedSeconds = secs
            hud.hp = currentHP
            hud.waveLevel = wave
            hud.skillsDodged = currentDodged
            hud.nearMissCount = nearMiss
        }
    }

    private func triggerLightHaptic() {
        guard thermal.allowHapticsNow else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.impactLight == nil {
                self.impactLight = UIImpactFeedbackGenerator(style: .light)
            }
            self.impactLight?.impactOccurred(intensity: 0.7)
        }
    }

    private func triggerHeavyHaptic() {
        guard thermal.allowHapticsNow else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.impactHeavy == nil {
                self.impactHeavy = UIImpactFeedbackGenerator(style: .medium)
            }
            self.impactHeavy?.impactOccurred(intensity: 0.85)
        }
    }
}
