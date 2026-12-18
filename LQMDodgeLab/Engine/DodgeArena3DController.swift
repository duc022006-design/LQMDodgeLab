import SceneKit
import UIKit
import Combine
import simd

/// Trạng thái HUD được tiết lưu (~1-3 lần/giây) kèm thông tin Avatar tướng vừa tung chiêu.
final class ArenaHUDState: ObservableObject {
    @Published var score: Int = 0
    @Published var elapsedSeconds: Int = 0
    @Published var hp: Int = 1000
    @Published var maxHP: Int = 1000
    @Published var infiniteHP: Bool = false
    @Published var waveLevel: Int = 1
    @Published var skillsDodged: Int = 0
    @Published var nearMissCount: Int = 0
    @Published var calloutText: String = ""
    @Published var activeEnemyBanner: HeroSkillDefinition? = nil
    @Published var isPausedByUser: Bool = false
    @Published var gameOverSummary: RunSummary? = nil

    /// Số nấc sinh mệnh còn lại (mỗi đòn trúng trừ 350 HP trên tổng 1000 HP -> 3 đòn hạ gục).
    var remainingLifePips: Int {
        guard hp > 0 else { return 0 }
        return min(3, max(1, Int(ceil(Double(hp) / 350.0))))
    }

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

/// Bộ điều khiển Đấu Trường 3D SceneKit (Metal) tỷ lệ thực 1:1 mét (1.0 đơn vị = 1.0m) chuẩn Đường Giữa Liên Quân Mobile:
/// - Địa hình Đường Giữa 25m (SW -> NE) + Sông 6m + 4 Bụi Cỏ ẩn thân + Ánh sáng mặt trời/bán cầu tự ngắt bóng đổ theo nhiệt độ.
/// - Camera phối cảnh `MOBACameraRig` (40° FOV, 54°/56° pitch, ~15m bề ngang mặt đất) đồng bộ 100% vector cảm ứng 2D -> 3D XZ.
/// - Di chuyển Zero-Inertia `MOBAMovementController` (5.35 m/s hoặc 6.20 m/s có Giày, xoay 36 rad/s, trụ Hitbox tách rời `r = 0.48m`).
/// - Nhân vật 3D `1.80m` từ `LocalModelLoader` (`.glb` local hoặc model 3D tích hợp có khớp chuyển động) + `MOBAHeroHUDAndHitFX` + `MOBASkillVFXManager`.
final class DodgeArena3DController: NSObject, SCNSceneRendererDelegate {
    let scene = SCNScene()

    // MARK: - 1:1 Meter Core Subsystems
    let cameraRig = MOBACameraRig()
    let movementController = MOBAMovementController()
    private(set) var hudAndHitFX: MOBAHeroHUDAndHitFX!
    private(set) var skillVFXManager: MOBASkillVFXManager!

    // MARK: - Dependencies
    private let mode: GameMode
    private let settings: PerformanceSettings
    private let thermal: ThermalManager
    private let scoreStore: ScoreStore
    private weak var hudState: ArenaHUDState?

    // MARK: - Scene Graph Nodes
    private let worldRoot = SCNNode()
    private let fxRoot = SCNNode()
    private let cameraNode = SCNNode()
    private var customMapNode: SCNNode?

    // MARK: - 1.80m Player Visual, HUD Rig & Ground Aim Indicators
    private var currentPlayableHeroID: String = ""
    private var playerVisual: HeroVisualInstance?
    private var playerHUDRig: MOBAHeroHUDRig?
    private var aimArrowNode: SCNNode!
    private var aimLandingRingNode: SCNNode!

    // MARK: - 1.80m Enemy 3D Caster Ambush Phantoms
    private struct ActiveCasterPhantom {
        let visual: HeroVisualInstance
        let hudRig: MOBAHeroHUDRig
        var originXZ: SIMD2<Float>
        var facingYaw: Float
        var remainingTime: Float
        var totalDuration: Float
        var windupTimer: Float
    }
    private var enemyCasterPhantoms: [String: ActiveCasterPhantom] = [:]

    // MARK: - Thread-Safe Input & Layout Bridge
    private let inputLock = NSLock()
    private var inputMoveVector = SIMD2<Float>(0, 0)
    private var inputAimPreview: (kind: AimPreviewKind, screenDir: SIMD2<Float>)? = nil
    private var pendingCommands: [PendingSkillCommand] = []
    private var pendingRestart: Bool = false
    private var pendingThemeRefresh: Bool = false
    private var pendingModelReload: Bool = false
    private var pendingViewportSize: CGSize? = nil

    // MARK: - Cached Applied Preferences (Zero Redundant SceneKit Updates)
    private var appliedOledDark: Bool?
    private var appliedSoftShadows: Bool?
    private var appliedCameraPreset: ArenaCameraPreset?
    private var appliedShowHitboxRing: Bool?

    // MARK: - Gameplay Simulation State (1:1 Meter MOBA Scale)
    private let standardMaxHP: Int = 1000
    private let damagePerSkillHit: Int = 350

    private var hp: Int = 1000
    private var maxHP: Int = 1000
    private var infiniteHP: Bool = false

    private var invulnTimer: Float = 0
    private var damageInvulnBlinkTimer: Float = 0
    private var flickerInvulnRemaining: Float = 0

    private var shieldCooldown: Float = 0
    private var shieldActiveRemaining: Float = 0
    let shieldMaxCooldown: Float = 9.5
    private let shieldActiveDuration: Float = 0.65

    var dashMaxCooldown: Float { movementController.dashMaxCooldownSeconds }
    var flickerMaxCooldown: Float { movementController.flickerMaxCooldownSeconds }

    // Spawner & Scoring State
    private var heroPool: [HeroSkillDefinition] = []
    private var rng = SplitMix64Generator(seed: 1)

    private var lastUpdateTime: TimeInterval = 0
    private var elapsedTime: Float = 0
    private var spawnTimer: Float = 0.70
    private var speedMultiplier: Float = 1.0
    private var score: Int = 0
    private var skillsDodged: Int = 0
    private var nearMissCount: Int = 0
    private var hitsTaken: Int = 0
    private var dodgedByHero: [String: Int] = [:]
    private var hitByHero: [String: Int] = [:]
    private var isGameOver: Bool = false
    private var isExternallyPaused: Bool = false

    // Throttled HUD Tracking
    private var publishedScore: Int = -1
    private var publishedSeconds: Int = -1
    private var publishedHP: Int = -1
    private var publishedWave: Int = -1
    private var publishedDodged: Int = -1
    private var calloutTimer: Float = 0

    // Haptics
    private var impactLight: UIImpactFeedbackGenerator?
    private var impactHeavy: UIImpactFeedbackGenerator?

    // MARK: - Initialization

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

        movementController.bootsEnabled = settings.bootsSpeedEnabled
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

    func requestModelReloadRefresh() {
        inputLock.lock()
        pendingModelReload = true
        pendingThemeRefresh = true
        inputLock.unlock()
    }

    func updateViewportSize(width: CGFloat, height: CGFloat) {
        guard width > 10, height > 10 else { return }
        inputLock.lock()
        pendingViewportSize = CGSize(width: width, height: height)
        inputLock.unlock()
    }

    // MARK: - 1:1 Meter 3D Scene, Environment, Camera & Pools Setup

    private func setup3DScene() {
        worldRoot.name = "moba_world_root"
        fxRoot.name = "moba_fx_root"
        cameraNode.name = "moba_main_camera"

        applySceneBackground(oledPureDark: settings.oledPureDark)
        scene.rootNode.addChildNode(worldRoot)
        scene.rootNode.addChildNode(fxRoot)

        // 1. Dựng Ánh sáng Stylized MOBA & Địa hình Đường Giữa 1:1m (25m giữa 2 trụ, rộng 8.6m, sông 6m, 4 bụi cỏ)
        MOBAEnvironmentBuilder.shared.buildMidLaneScene(
            in: worldRoot,
            oledPureDark: settings.oledPureDark,
            allowSoftShadows: settings.softShadowsEnabled,
            thermal: thermal,
            settings: settings
        )
        appliedOledDark = settings.oledPureDark
        appliedSoftShadows = settings.softShadowsEnabled

        // Nếu người chơi có chép `map.glb` vào `assets/models/`, gắn bản đồ tùy chỉnh và ẩn địa hình procedural
        syncCustomMapNode()

        // 2. Cấu hình Camera phối cảnh 1:1m (40° FOV, 54° pitch, SW->NE chéo màn hình, ngang ~15.0m)
        cameraRig.applyPreset(settings.cameraPreset)
        appliedCameraPreset = settings.cameraPreset
        cameraRig.configureCamera(cameraNode, initialFocusPos: .zero)
        scene.rootNode.addChildNode(cameraNode)

        // 3. Khởi tạo bộ quản lý HUD 3D + Hit Feedback (chớp đỏ 0.12s, rung camera 0.10s, hạt nổ 3D, chữ nổi "-350")
        hudAndHitFX = MOBAHeroHUDAndHitFX(fxRoot: fxRoot, thermal: thermal)
        hudAndHitFX.onCameraMicroShake = { [weak self] intensityMeters, durationSeconds in
            self?.cameraRig.triggerShake(intensity: intensityMeters, duration: durationSeconds)
        }

        // 4. Khởi tạo bộ quản lý Decal cảnh báo tiến trình (y = 0.025m) & Đạn 3D tỉ lệ 1:1m
        skillVFXManager = MOBASkillVFXManager(fxRoot: fxRoot, thermal: thermal)

        // 5. Dựng Tướng 3D người chơi cao chuẩn 1.80m (chân chạm y = 0.0) + Vòng chân mũi tên + Thanh máu Billboard y = 2.15m
        rebuildPlayableHeroIfNeeded(force: true)

        // 6. Dựng mũi tên & vòng đáp ngắm trước 1:1m cho Lướt / Tốc Biến
        buildAimIndicators()
    }

    private func applySceneBackground(oledPureDark: Bool) {
        scene.background.contents = oledPureDark
            ? UIColor(red: 0.02, green: 0.03, blue: 0.06, alpha: 1.0)
            : UIColor(red: 0.05, green: 0.08, blue: 0.14, alpha: 1.0)
    }

    private func syncCustomMapNode() {
        customMapNode?.removeFromParentNode()
        customMapNode = nil

        if let loadedMap = LocalModelLoader.shared.makeCustomMapNode(targetHorizontalSpanMeters: 34.0) {
            loadedMap.name = "moba_custom_map_glb"
            worldRoot.addChildNode(loadedMap)
            customMapNode = loadedMap
            MOBAEnvironmentBuilder.shared.setProceduralTerrainHidden(true)
        } else {
            MOBAEnvironmentBuilder.shared.setProceduralTerrainHidden(false)
        }
    }

    private func rebuildPlayableHeroIfNeeded(force: Bool = false) {
        let hero = settings.selectedPlayableHero
        guard force || hero.id != currentPlayableHeroID || playerVisual == nil || playerHUDRig == nil else {
            return
        }

        playerVisual?.rootNode.removeFromParentNode()
        playerHUDRig?.rootNode.removeFromParentNode()

        currentPlayableHeroID = hero.id

        let visual = LocalModelLoader.shared.makeHeroVisualInstance(for: hero)
        worldRoot.addChildNode(visual.rootNode)
        hudAndHitFX.registerHeroModelForHitFlash(visual.modelNode)
        // Đồng bộ lại SCNSkinner.baseGeometry vào bản SCNGeometry/SCNMaterial riêng vừa tách bởi Hit-Flash
        LocalModelLoader.resyncSkinnersToCurrentGeometry(in: visual.modelNode)
        playerVisual = visual

        let hudRig = hudAndHitFX.makePlayerHUDRig(
            hero: hero,
            hitboxRadiusMeters: movementController.hitbox.radius,
            initialHP: hp,
            maxHP: maxHP,
            infiniteHP: infiniteHP,
            attachTo: worldRoot
        )
        let showRing = effectiveShowHitboxRing()
        hudRig.setHitboxRingVisible(showRing)
        appliedShowHitboxRing = showRing
        hudRig.syncPose(worldXZ: movementController.positionXZ, facingYaw: movementController.facingYawRadians)
        playerHUDRig = hudRig

        visual.update(
            dt: 0.016,
            worldPosition: movementController.positionXZ,
            facingYaw: movementController.facingYawRadians,
            state: .idle
        )
    }

    private func clearAndRebuildEnemyPhantomsOnReload() {
        for (_, phantom) in enemyCasterPhantoms {
            phantom.visual.rootNode.removeFromParentNode()
            phantom.hudRig.rootNode.removeFromParentNode()
        }
        enemyCasterPhantoms.removeAll(keepingCapacity: true)
    }

    private func buildAimIndicators() {
        let assets = Arena3DAssets.shared

        // Mũi tên ngắm kỹ năng dưới đất rộng 0.72m, gốc (0, 0) tại chân tướng, kéo dài theo tầm đáp thực tế (mét)
        let arrowPlane = SCNPlane(width: 1.0, height: 0.72)
        let arrowMat = SCNMaterial()
        arrowMat.lightingModel = .constant
        arrowMat.diffuse.contents = assets.aimArrowTexture
        arrowMat.multiply.contents = UIColor(red: 0.30, green: 0.94, blue: 1.00, alpha: 0.88)
        arrowMat.writesToDepthBuffer = false
        arrowMat.blendMode = .add
        arrowPlane.materials = [arrowMat]

        let arrowChild = SCNNode(geometry: arrowPlane)
        arrowChild.eulerAngles.x = -.pi * 0.5
        arrowChild.position = SCNVector3(0.5, 0, 0)
        arrowChild.castsShadow = false

        aimArrowNode = SCNNode()
        aimArrowNode.name = "moba_skill_aim_arrow"
        aimArrowNode.addChildNode(arrowChild)
        aimArrowNode.isHidden = true
        fxRoot.addChildNode(aimArrowNode)

        // Vòng đáp đường kính 1.12m (khớp bán kính vòng định vị chân 0.56m của tướng)
        let ringPlane = SCNPlane(width: 1.12, height: 1.12)
        let ringMat = SCNMaterial()
        ringMat.lightingModel = .constant
        ringMat.diffuse.contents = assets.magicRingTexture
        ringMat.multiply.contents = UIColor(red: 1.00, green: 0.86, blue: 0.28, alpha: 0.95)
        ringMat.writesToDepthBuffer = false
        ringMat.blendMode = .add
        ringPlane.materials = [ringMat]

        let ringChild = SCNNode(geometry: ringPlane)
        ringChild.eulerAngles.x = -.pi * 0.5
        ringChild.castsShadow = false

        aimLandingRingNode = SCNNode()
        aimLandingRingNode.name = "moba_skill_aim_landing_ring"
        aimLandingRingNode.addChildNode(ringChild)
        aimLandingRingNode.isHidden = true
        fxRoot.addChildNode(aimLandingRingNode)
    }

    private func effectiveShowHitboxRing() -> Bool {
        if case .customPractice(let cfg) = mode {
            return cfg.showHitboxGuides
        }
        return settings.showHitboxRing
    }

    // MARK: - Match Configuration & Reset

    private func configureModeParameters() {
        maxHP = standardMaxHP
        switch mode {
        case .endless:
            heroPool = HeroSkillDefinition.allSixteen
            speedMultiplier = 1.0
            infiniteHP = false
            rng = SplitMix64Generator(seed: UInt64.random(in: 1...UInt64.max))
        case .dailyChallenge(let dateKey):
            heroPool = HeroSkillDefinition.allSixteen
            speedMultiplier = 1.05
            infiniteHP = false
            rng = SplitMix64Generator(seed: SplitMix64Generator.seed(forDateKey: dateKey))
        case .customPractice(let cfg):
            let chosen = cfg.selectedHeroIDs.compactMap(HeroSkillDefinition.byID)
            heroPool = chosen.isEmpty ? HeroSkillDefinition.allSixteen : chosen
            speedMultiplier = cfg.speedMultiplier
            infiniteHP = cfg.infiniteHealth
            rng = SplitMix64Generator(seed: UInt64.random(in: 1...UInt64.max))
        }
    }

    private func resetMatchInternal() {
        skillVFXManager.resetAll()
        hudAndHitFX.resetAll()

        for (_, phantom) in enemyCasterPhantoms {
            phantom.visual.rootNode.isHidden = true
            phantom.hudRig.rootNode.isHidden = true
        }

        configureModeParameters()
        hp = maxHP
        invulnTimer = 0.75
        damageInvulnBlinkTimer = 0
        flickerInvulnRemaining = 0
        shieldCooldown = 0
        shieldActiveRemaining = 0

        // Đặt tướng tại tâm giao lộ Đường Giữa - Sông `(0, 0)`, hướng mặt dọc Đường Giữa về phía Trụ Đỏ (SW -> NE)
        movementController.bootsEnabled = settings.bootsSpeedEnabled
        movementController.reset(positionXZ: .zero, facingXZ: MOBAMapConfig.laneAxis)

        rebuildPlayableHeroIfNeeded(force: false)
        refreshVisualPreferencesInternal(force: true)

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

        if let visual = playerVisual {
            visual.facingPivot.opacity = 1.0
            visual.setBrushStealth(isInsideBrush: false)
            visual.update(
                dt: 0.016,
                worldPosition: movementController.positionXZ,
                facingYaw: movementController.facingYawRadians,
                state: .idle
            )
        }

        if let hudRig = playerHUDRig {
            hudRig.syncPose(worldXZ: movementController.positionXZ, facingYaw: movementController.facingYawRadians)
            hudRig.setShieldDomeActive(false)
            hudRig.updatePlayerHealth(hero: settings.selectedPlayableHero, hp: hp, maxHP: maxHP, infiniteHP: infiniteHP)
        }

        aimArrowNode.isHidden = true
        aimLandingRingNode.isHidden = true
        cameraRig.snapToTarget(
            cameraNode: cameraNode,
            targetWorldPos: SIMD3<Float>(movementController.positionXZ.x, 0.0, movementController.positionXZ.y)
        )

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
            hud.hp = mHP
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

    private func refreshVisualPreferencesInternal(force: Bool = false) {
        movementController.bootsEnabled = settings.bootsSpeedEnabled

        let oled = settings.oledPureDark
        let softShadows = settings.softShadowsEnabled
        if force || appliedOledDark != oled || appliedSoftShadows != softShadows {
            applySceneBackground(oledPureDark: oled)
            MOBAEnvironmentBuilder.shared.updateThemeAndShadowPolicy(
                in: worldRoot,
                oledPureDark: oled,
                allowSoftShadows: softShadows,
                thermal: thermal,
                settings: settings
            )
            appliedOledDark = oled
            appliedSoftShadows = softShadows
        }

        let preset = settings.cameraPreset
        if force || appliedCameraPreset != preset {
            cameraRig.applyPreset(preset)
            appliedCameraPreset = preset
        }

        rebuildPlayableHeroIfNeeded(force: false)

        let showRing = effectiveShowHitboxRing()
        if force || appliedShowHitboxRing != showRing {
            playerHUDRig?.setHitboxRingVisible(showRing)
            for (_, phantom) in enemyCasterPhantoms {
                phantom.hudRig.setHitboxRingVisible(showRing)
            }
            appliedShowHitboxRing = showRing
        }

        if !settings.showEnemyCasterModels {
            for (_, phantom) in enemyCasterPhantoms {
                phantom.visual.rootNode.isHidden = true
                phantom.hudRig.rootNode.isHidden = true
            }
        }
    }

    // MARK: - Main 1:1 Meter SceneKit Render Loop (45 / 60 / 120 FPS)

    func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
        inputLock.lock()
        let doRestart = pendingRestart
        pendingRestart = false
        let doReloadModels = pendingModelReload
        pendingModelReload = false
        let doTheme = pendingThemeRefresh
        pendingThemeRefresh = false
        let newViewport = pendingViewportSize
        pendingViewportSize = nil
        let paused = isExternallyPaused
        let screenMoveVec = inputMoveVector
        let aimPreview = inputAimPreview
        let cmds = pendingCommands
        pendingCommands.removeAll(keepingCapacity: true)
        inputLock.unlock()

        if let vp = newViewport {
            cameraRig.updateViewportSize(width: vp.width, height: vp.height)
        }

        if doReloadModels {
            syncCustomMapNode()
            clearAndRebuildEnemyPhantomsOnReload()
            rebuildPlayableHeroIfNeeded(force: true)
        }

        if doRestart {
            resetMatchInternal()
        } else if doTheme {
            refreshVisualPreferencesInternal(force: false)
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
        movementController.bootsEnabled = settings.bootsSpeedEnabled
        updateTimers(dt: dt)

        // 1. Thực thi lệnh kỹ năng Lướt / Tốc Biến / Băng Sương (quy đổi hướng kéo 2D sang mặt phẳng đất XZ qua Camera)
        for cmd in cmds {
            switch cmd {
            case .dash(let screenDir):
                triggerDash(screenDirection: screenDir)
            case .flicker(let screenDir):
                triggerFlicker(screenDirection: screenDir)
            case .shield:
                triggerShield()
            }
        }

        // 2. Quy đổi Joystick 2D -> Vector thế giới XZ đồng bộ góc xoay Camera & cập nhật di chuyển Zero-Inertia
        let worldMoveVec = cameraRig.screenInputToWorldVector(screenMoveVec)
        movementController.update(dt: dt, worldMoveDirection: worldMoveVec)

        // 3. Đồng bộ model 3D 1.80m, hoạt ảnh Idle/Run/Hit/Dash, ẩn thân bụi cỏ sông, HUD vòng chân & Camera
        updatePlayerVisualsHUDAndCamera(dt: dt, aimPreview: aimPreview)

        // 4. Cập nhật dòng nước sông Ngọc Bích & độ rung lá 4 bụi cỏ ven sông
        MOBAEnvironmentBuilder.shared.updateEnvironment(
            dt: dt,
            heroWorldXZ: movementController.positionXZ,
            heroVisualNode: nil
        )

        // 5. Cập nhật bóng Tướng Địch 3D 1.80m tung chiêu, bộ sinh chiêu thức & va chạm quét 1:1m
        updateEnemyCasterPhantoms(dt: dt)
        updateSpawner(dt: dt, playerWorldMoveVec: worldMoveVec)
        resolveSkillVFXAndCollisions(dt: dt)

        // 6. Cập nhật chớp đỏ vật liệu 0.12s, mảnh vỡ 3D pooled và chữ nổi "-350" / "NÉ SÁT NÚT!"
        hudAndHitFX.update(dt: dt)

        if calloutTimer > 0 {
            calloutTimer -= dt
            if calloutTimer <= 0 {
                DispatchQueue.main.async { [weak self] in
                    self?.hudState?.calloutText = ""
                    self?.hudState?.activeEnemyBanner = nil
                }
            }
        }

        hudState?.liveDashCooldown = movementController.dashCooldownRemaining
        hudState?.liveFlickerCooldown = movementController.flickerCooldownRemaining
        hudState?.liveShieldCooldown = shieldCooldown
        syncHUDIfNeeded(force: false)
    }

    // MARK: - Per-Frame Player, HUD & Camera Synchronization

    private func updateTimers(dt: Float) {
        if shieldCooldown > 0 { shieldCooldown = max(0, shieldCooldown - dt) }
        if shieldActiveRemaining > 0 { shieldActiveRemaining = max(0, shieldActiveRemaining - dt) }
        if flickerInvulnRemaining > 0 { flickerInvulnRemaining = max(0, flickerInvulnRemaining - dt) }
        if invulnTimer > 0 { invulnTimer = max(0, invulnTimer - dt) }
        if damageInvulnBlinkTimer > 0 { damageInvulnBlinkTimer = max(0, damageInvulnBlinkTimer - dt) }
    }

    private func updatePlayerVisualsHUDAndCamera(
        dt: Float,
        aimPreview: (kind: AimPreviewKind, screenDir: SIMD2<Float>)?
    ) {
        let playerXZ = movementController.positionXZ
        let facingYaw = movementController.facingYawRadians

        // Trạng thái hoạt ảnh nhân vật 1.80m (tự động co giãn nhịp bước chân theo 5.35 m/s vs 6.20 m/s)
        let animState: CharacterAnimationState
        if movementController.isDashing {
            animState = .dash
        } else if movementController.currentSpeedMetersPerSec > 0.05 {
            animState = .run(speedMetersPerSec: movementController.currentSpeedMetersPerSec)
        } else {
            animState = .idle
        }

        if let visual = playerVisual {
            visual.update(
                dt: dt,
                worldPosition: playerXZ,
                facingYaw: facingYaw,
                state: animState
            )
            visual.setBrushStealth(isInsideBrush: movementController.isInsideRiverBrush)

            if damageInvulnBlinkTimer > 0 {
                visual.facingPivot.opacity = (Int(elapsedTime * 22.0) % 2 == 0) ? 0.42 : 1.0
            } else if abs(visual.facingPivot.opacity - 1.0) > 0.01 {
                visual.facingPivot.opacity = 1.0
            }
        }

        if let hudRig = playerHUDRig {
            hudRig.syncPose(worldXZ: playerXZ, facingYaw: facingYaw)
            hudRig.setShieldDomeActive(shieldActiveRemaining > 0, dt: dt)
        }

        // Hiển thị mũi tên & vòng đáp ngắm trước trên mặt đất 1:1m (đã tính trượt tường & trụ)
        if let preview = aimPreview {
            let worldAimDir: SIMD2<Float>? = CollisionMath.lengthSquared(preview.screenDir) > 1e-4
                ? cameraRig.screenInputToWorldDirection(preview.screenDir)
                : nil
            let isFlicker = (preview.kind == .flicker)
            let result = movementController.previewSkillDestination(
                isFlicker: isFlicker,
                worldDirection: worldAimDir
            )

            let delta = result.destinationXZ - result.originXZ
            let arrowDir = CollisionMath.lengthSquared(delta) > 1e-4
                ? CollisionMath.normalize(delta)
                : result.directionXZ
            let lenMeters = max(0.35, result.effectiveDistanceMeters)

            let tint = isFlicker
                ? UIColor(red: 1.00, green: 0.85, blue: 0.28, alpha: 0.90)
                : UIColor(red: 0.26, green: 0.92, blue: 1.00, alpha: 0.88)
            aimArrowNode.childNodes.first?.geometry?.firstMaterial?.multiply.contents = tint
            aimLandingRingNode.childNodes.first?.geometry?.firstMaterial?.multiply.contents = tint

            aimArrowNode.isHidden = false
            aimArrowNode.position = SCNVector3(result.originXZ.x, 0.032, result.originXZ.y)
            aimArrowNode.eulerAngles.y = atan2(-arrowDir.y, arrowDir.x)
            aimArrowNode.scale = SCNVector3(lenMeters, 1.0, 1.0)

            aimLandingRingNode.isHidden = false
            aimLandingRingNode.position = SCNVector3(result.destinationXZ.x, 0.035, result.destinationXZ.y)
        } else {
            aimArrowNode.isHidden = true
            aimLandingRingNode.isHidden = true
        }

        // Cập nhật Camera phối cảnh 40° FOV, 54° pitch bám mượt theo bước chân tướng + rung chấn 0.10s khi trúng đòn
        cameraRig.updateCamera(cameraNode: cameraNode, targetWorldPos: playerXZ, dt: dt)
    }

    // MARK: - Player Defensive MOBA Skills (1:1 Meter Scale)

    private func triggerDash(screenDirection: SIMD2<Float>) {
        let worldDir: SIMD2<Float>? = CollisionMath.lengthSquared(screenDirection) > 1e-4
            ? cameraRig.screenInputToWorldDirection(screenDirection)
            : nil

        guard movementController.triggerDash(worldDirection: worldDir) else { return }

        skillVFXManager.spawnShockwave(
            at: movementController.positionXZ,
            startRadiusMeters: 0.28,
            endRadiusMeters: 1.08,
            color: settings.selectedPlayableHero.primaryColor.uiColor,
            duration: 0.22
        )
        SoundEngine.shared.play(.dash, enabled: settings.soundEnabled)
        triggerLightHaptic()
    }

    private func triggerFlicker(screenDirection: SIMD2<Float>) {
        let worldDir: SIMD2<Float>? = CollisionMath.lengthSquared(screenDirection) > 1e-4
            ? cameraRig.screenInputToWorldDirection(screenDirection)
            : nil

        let result = movementController.triggerFlicker(worldDirection: worldDir)
        guard result.didActivate else { return }

        flickerInvulnRemaining = 0.12
        invulnTimer = max(invulnTimer, 0.12)

        let gold = UIColor(red: 1.00, green: 0.86, blue: 0.26, alpha: 1.0)
        skillVFXManager.spawnShockwave(
            at: result.fromXZ,
            startRadiusMeters: 0.58,
            endRadiusMeters: 0.16,
            color: gold,
            duration: 0.18
        )
        skillVFXManager.spawnShockwave(
            at: result.toXZ,
            startRadiusMeters: 0.24,
            endRadiusMeters: 1.28,
            color: gold,
            duration: 0.25
        )
        SoundEngine.shared.play(.flicker, enabled: settings.soundEnabled)
        triggerLightHaptic()
    }

    private func triggerShield() {
        guard shieldCooldown <= 0 else { return }
        shieldCooldown = shieldMaxCooldown
        shieldActiveRemaining = shieldActiveDuration
        invulnTimer = max(invulnTimer, shieldActiveDuration)
        playerHUDRig?.setShieldDomeActive(true)

        skillVFXManager.spawnShockwave(
            at: movementController.positionXZ,
            startRadiusMeters: 0.35,
            endRadiusMeters: 1.38,
            color: UIColor(red: 0.36, green: 0.92, blue: 1.00, alpha: 1.0),
            duration: 0.26
        )
        SoundEngine.shared.play(.purify, enabled: settings.soundEnabled)
        triggerLightHaptic()
    }

    // MARK: - 1.80m Enemy 3D Caster Ambush Phantoms (Lane, River & Brushes)

    private func presentEnemyCasterPhantom(
        def: HeroSkillDefinition,
        castOriginXZ: SIMD2<Float>,
        aimTargetXZ: SIMD2<Float>,
        telegraphDuration: Float
    ) {
        guard settings.showEnemyCasterModels else { return }

        let dir = CollisionMath.normalize(aimTargetXZ - castOriginXZ)
        let yaw = MOBAMapConfig.facingYaw(for: dir)
        let totalDur = telegraphDuration + 0.42

        var entry: ActiveCasterPhantom
        if let existing = enemyCasterPhantoms[def.id] {
            entry = existing
        } else {
            let visual = LocalModelLoader.shared.makeEnemyVisualInstance(for: def)
            worldRoot.addChildNode(visual.rootNode)

            let hudRig = hudAndHitFX.makeEnemyHUDRig(
                enemy: def,
                hitboxRadiusMeters: MOBAMapConfig.defaultHeroHitboxRadius,
                attachTo: worldRoot
            )
            hudRig.setHitboxRingVisible(effectiveShowHitboxRing())

            entry = ActiveCasterPhantom(
                visual: visual,
                hudRig: hudRig,
                originXZ: castOriginXZ,
                facingYaw: yaw,
                remainingTime: totalDur,
                totalDuration: totalDur,
                windupTimer: telegraphDuration
            )
        }

        entry.originXZ = castOriginXZ
        entry.facingYaw = yaw
        entry.remainingTime = totalDur
        entry.totalDuration = totalDur
        entry.windupTimer = telegraphDuration

        entry.visual.rootNode.opacity = 0.96
        entry.visual.rootNode.isHidden = false
        entry.visual.setBrushStealth(isInsideBrush: false)
        entry.visual.update(dt: 0.016, worldPosition: castOriginXZ, facingYaw: yaw, state: .idle)

        entry.hudRig.rootNode.opacity = 0.96
        entry.hudRig.rootNode.isHidden = false
        entry.hudRig.syncPose(worldXZ: castOriginXZ, facingYaw: yaw)

        enemyCasterPhantoms[def.id] = entry
    }

    private func updateEnemyCasterPhantoms(dt: Float) {
        for (key, var entry) in enemyCasterPhantoms {
            guard !entry.visual.rootNode.isHidden else { continue }
            entry.remainingTime -= dt
            entry.windupTimer -= dt

            // Khi vừa hết thời gian gồng chiêu, tướng địch rướn người phóng chiêu (.dash) rồi hồi về .idle
            let castState: CharacterAnimationState = (entry.windupTimer <= 0 && entry.windupTimer > -0.20)
                ? .dash
                : .idle
            entry.visual.update(
                dt: dt,
                worldPosition: entry.originXZ,
                facingYaw: entry.facingYaw,
                state: castState
            )
            entry.hudRig.syncPose(worldXZ: entry.originXZ, facingYaw: entry.facingYaw)

            if entry.remainingTime <= 0 {
                entry.visual.rootNode.isHidden = true
                entry.hudRig.rootNode.isHidden = true
            } else if entry.remainingTime < 0.26 {
                let fade = CGFloat(max(0, entry.remainingTime / 0.26))
                entry.visual.rootNode.opacity = fade
                entry.hudRig.rootNode.opacity = fade
            }
            enemyCasterPhantoms[key] = entry
        }
    }

    // MARK: - 1:1 Meter Spawner (16 Heroes + 3 Core Benchmark Archetypes)

    private func currentWaveLevel() -> Int {
        max(1, Int(elapsedTime / 15.0) + 1)
    }

    private func updateSpawner(dt: Float, playerWorldMoveVec: SIMD2<Float>) {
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

        guard !eligible.isEmpty else { return }

        let hero = eligible[rng.nextInt(upperBound: eligible.count)]
        spawnSkill1to1Meters(hero, speedScale: diffScale, playerWorldMoveVec: playerWorldMoveVec)

        if case .customPractice = mode { return }
        if wave >= 4 && skillVFXManager.activeSkillCount < 12 && rng.nextFloat(in: 0...1) < min(0.34, Float(wave - 3) * 0.08) {
            let second = eligible[rng.nextInt(upperBound: eligible.count)]
            spawnSkill1to1Meters(second, speedScale: diffScale, playerWorldMoveVec: playerWorldMoveVec)
        }
    }

    /// Chọn vị trí phục kích chiến thuật cho Tướng Địch theo chuẩn Đường Giữa 1:1m (Bụi cỏ sông, Bờ sông, Vách đá sườn hoặc trước Trụ).
    private func selectTacticalCasterOriginXZ(around playerXZ: SIMD2<Float>) -> SIMD2<Float> {
        // 32% cơ hội phục kích trực tiếp từ 1 trong 4 Bụi Cỏ ven sông nếu khoảng cách hợp lý (6.0m - 12.8m)
        if rng.nextFloat(in: 0...1) < 0.32 {
            let brushes = MOBAMapConfig.brushZones
            let startIdx = rng.nextInt(upperBound: brushes.count)
            for offset in 0..<brushes.count {
                let candidate = brushes[(startIdx + offset) % brushes.count].centerXZ
                let dist = simd_distance(candidate, playerXZ)
                if dist >= 6.0 && dist <= 12.8 {
                    return candidate
                }
            }
        }

        let angle = rng.nextFloat(in: 0...(Float.pi * 2.0))
        let distance = rng.nextFloat(in: 7.4...11.2)
        let candidate = MOBAMapConfig.ambushCasterPosition(
            around: playerXZ,
            angleRadians: angle,
            distanceMeters: distance
        )
        if simd_distance(candidate, playerXZ) >= 6.0 {
            return candidate
        }
        // Nếu người chơi đang ép sát rìa biên khiến điểm đó quá gần, đổi sang hướng đối diện để đảm bảo cự ly phản xạ công bằng
        return MOBAMapConfig.ambushCasterPosition(
            around: playerXZ,
            angleRadians: angle + .pi,
            distanceMeters: distance
        )
    }

    private func spawnSkill1to1Meters(
        _ def: HeroSkillDefinition,
        speedScale: Float,
        playerWorldMoveVec: SIMD2<Float>
    ) {
        let playerXZ = movementController.positionXZ
        let leadMeters = rng.nextFloat(in: 0.45...1.65)
        let rawTargetXZ = playerXZ + playerWorldMoveVec * leadMeters
        let targetEstimateXZ = MOBAMapConfig.resolveWalkablePosition(
            from: playerXZ,
            to: rawTargetXZ,
            radius: 0.45
        )

        let casterOriginXZ = selectTacticalCasterOriginXZ(around: playerXZ)
        let meterProfile = MOBASkillMeterProfile.from(hero: def, speedScale: speedScale)

        presentEnemyCasterPhantom(
            def: def,
            castOriginXZ: casterOriginXZ,
            aimTargetXZ: (def.pattern == .sniperLock || def.id == "ilumia_global") ? playerXZ : targetEstimateXZ,
            telegraphDuration: meterProfile.telegraphSeconds
        )

        // Sử dụng trực tiếp 3 bài tập Benchmark chuẩn mực cho 3 tướng đại diện (Grakk 20 m/s, Điêu Thuyền 0.6s AoE, Elsu 0.3s Laser Lock)
        // và bộ quy đổi 1:1m đầy đủ cho toàn bộ 13 vị tướng còn lại!
        switch def.id {
        case "grakk_hook":
            skillVFXManager.spawnBenchmarkArchetype(
                .highSpeedHookLinear,
                originXZ: casterOriginXZ,
                targetXZ: targetEstimateXZ,
                speedMultiplier: speedScale
            )
        case "dieuthuyen_freeze":
            skillVFXManager.spawnBenchmarkArchetype(
                .delayedCircularAoE,
                originXZ: casterOriginXZ,
                targetXZ: targetEstimateXZ,
                speedMultiplier: speedScale
            )
        case "elsu_snipe":
            skillVFXManager.spawnBenchmarkArchetype(
                .sniperLaserLock,
                originXZ: casterOriginXZ,
                targetXZ: playerXZ,
                speedMultiplier: speedScale
            )
            SoundEngine.shared.play(.warning, enabled: settings.soundEnabled)
        case "ilumia_global":
            skillVFXManager.spawnHeroSkill1to1Meters(
                def,
                originXZ: casterOriginXZ,
                targetXZ: playerXZ,
                playerMoveDirXZ: playerWorldMoveVec,
                speedMultiplier: speedScale
            )
        default:
            let moveDir = CollisionMath.lengthSquared(playerWorldMoveVec) > 0.02
                ? CollisionMath.normalize(playerWorldMoveVec)
                : movementController.facingDirectionXZ
            skillVFXManager.spawnHeroSkill1to1Meters(
                def,
                originXZ: casterOriginXZ,
                targetXZ: targetEstimateXZ,
                playerMoveDirXZ: moveDir,
                speedMultiplier: speedScale
            )
        }
    }

    // MARK: - Swept 1:1 Meter Collision Resolution & Hit Feedback

    private func resolveSkillVFXAndCollisions(dt: Float) {
        let hitbox = movementController.hitbox
        let events = skillVFXManager.update(
            dt: dt,
            playerWorldXZ: hitbox.centerXZ,
            playerHitRadiusMeters: hitbox.radius
        )

        guard !events.isEmpty else { return }

        for event in events {
            switch event {
            case .sniperLocked(let heroID, _, _):
                SoundEngine.shared.play(.warning, enabled: settings.soundEnabled)
                if calloutTimer <= 0.15 {
                    showCallout(text: "Elsu khóa tâm 0.3s — Lách gấp!", heroID: heroID)
                }

            case .playerHit(let heroID, let heroName, let impactXZ, let color):
                handlePlayerHit(heroID: heroID, heroName: heroName, impactXZ: impactXZ, skillColor: color)

            case .skillDodged(let heroID, let heroName, let baseScore, let nearMiss):
                handleSkillDodged(heroID: heroID, heroName: heroName, baseScore: baseScore, nearMiss: nearMiss)
            }
        }
    }

    private func handlePlayerHit(
        heroID: String,
        heroName: String,
        impactXZ: SIMD2<Float>,
        skillColor: UIColor
    ) {
        guard !isGameOver else { return }

        // Nếu người chơi bật Băng Sương hoặc vừa Tốc Biến lách đòn đúng khoảnh khắc i-frame -> Miễn thương hoàn hảo!
        if shieldActiveRemaining > 0 || flickerInvulnRemaining > 0 {
            hudAndHitFX.triggerImmuneBlockFeedback(at: movementController.positionXZ, text: "MIỄN THƯƠNG!")
            SoundEngine.shared.play(.nearMiss, enabled: settings.soundEnabled)
            showCallout(text: "Miễn thương \(heroName)! +25", heroID: heroID)
            score += 25
            nearMissCount += 1
            return
        }

        // Bỏ qua sát thương trùng lặp trong thời gian hồi phục ngắn ngay sau khi vừa bị trúng chiêu
        guard invulnTimer <= 0 else { return }

        hitsTaken += 1
        hitByHero[heroID, default: 0] += 1
        invulnTimer = 0.88
        damageInvulnBlinkTimer = 0.88

        // Kích hoạt trọn bộ Hit Feedback 1:1m:
        // 1) Hoạt ảnh giật lùi .hit, 2) Chớp đỏ vật liệu 0.12s (0 leak), 3) Rung camera 0.10s, 4) Hạt vỡ 3D, 5) Chữ nổi "-350"
        playerVisual?.triggerHit(duration: 0.22)
        hudAndHitFX.triggerPlayerHitFeedback(
            on: playerVisual?.modelNode,
            at: impactXZ,
            damageText: "-\(damagePerSkillHit)",
            burstColor: skillColor,
            shakeIntensityMeters: 0.13,
            shakeDurationSeconds: 0.10
        )

        SoundEngine.shared.play(.hit, enabled: settings.soundEnabled)
        triggerHeavyHaptic()
        showCallout(text: "Trúng \(heroName)! -\(damagePerSkillHit)", heroID: heroID)

        if !infiniteHP {
            hp = max(0, hp - damagePerSkillHit)
            playerHUDRig?.updatePlayerHealth(
                hero: settings.selectedPlayableHero,
                hp: hp,
                maxHP: maxHP,
                infiniteHP: infiniteHP
            )
            if hp == 0 {
                finishMatch()
            }
        }
    }

    private func handleSkillDodged(
        heroID: String,
        heroName: String,
        baseScore: Int,
        nearMiss: Bool
    ) {
        guard !isGameOver else { return }

        skillsDodged += 1
        dodgedByHero[heroID, default: 0] += 1

        var earned = baseScore
        if nearMiss {
            nearMissCount += 1
            earned += 20
            hudAndHitFX.triggerNearMissFeedback(at: movementController.positionXZ, text: "NÉ SÁT NÚT!")
            SoundEngine.shared.play(.nearMiss, enabled: settings.soundEnabled)
            showCallout(text: "Né sát nút \(heroName)! +20", heroID: heroID)
        }
        score += earned
    }

    // MARK: - Match Completion, HUD Throttling & Haptics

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
        let liveScore = isGameOver ? score : (score + secs * 5)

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
        let currentMaxHP = maxHP
        let currentDodged = skillsDodged
        DispatchQueue.main.async { [weak self] in
            guard let hud = self?.hudState else { return }
            hud.maxHP = currentMaxHP
            hud.hp = currentHP
            hud.score = liveScore
            hud.elapsedSeconds = secs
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
