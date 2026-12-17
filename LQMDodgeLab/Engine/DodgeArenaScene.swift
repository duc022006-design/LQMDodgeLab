import SpriteKit
import UIKit
import Combine
import simd

/// Trạng thái HUD được tiết lưu (chỉ cập nhật khi giá trị số nguyên đổi, ~1-3 lần/giây)
/// giúp SwiftUI KHÔNG bị re-render 60 lần/giây gây nóng máy!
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
    @Published var isPausedByUser: Bool = false
    @Published var gameOverSummary: RunSummary? = nil
}

/// Đấu trường tập né chiêu màn ngang dựng thuần bằng SpriteKit + Metal.
final class DodgeArenaScene: SKScene {
    // MARK: - Dependencies & Mode
    private let mode: GameMode
    private let settings: PerformanceSettings
    private let thermal: ThermalManager
    private let scoreStore: ScoreStore
    private weak var hudState: ArenaHUDState?

    // MARK: - Pools & Layers
    private let worldLayer = SKNode()
    private let hudLayer = SKNode()
    private var floorSprite: SKSpriteNode?

    private var telegraphPool: SpritePool!
    private var fillPool: SpritePool!
    private var projectilePool: SpritePool!
    private var fxPool: SpritePool!

    // MARK: - Player State
    private var playerNode: SKSpriteNode!
    private var playerHitboxNode: SKSpriteNode!
    private var playerShieldNode: SKSpriteNode!

    private var playerPos = SIMD2<Float>(0, 0)
    private var playerFacing = SIMD2<Float>(1, 0)
    private let playerHitRadius: Float = 13.0
    private let playerMoveSpeed: Float = 232.0
    private var hp: Int = 3
    private var maxHP: Int = 3
    private var infiniteHP: Bool = false
    private var invulnTimer: Float = 0
    private var damageFlashTimer: Float = 0

    // Dash state (Lướt)
    private var dashActiveTimer: Float = 0
    private var dashDirection = SIMD2<Float>(1, 0)
    private let dashDuration: Float = 0.16
    private let dashSpeed: Float = 720.0
    private var dashCooldown: Float = 0
    private let dashMaxCooldown: Float = 4.2

    // Flicker state (Tốc Biến)
    private var flickerCooldown: Float = 0
    private let flickerMaxCooldown: Float = 11.0
    private let flickerDistance: Float = 148.0

    // Purify / Arctic Orb state (Băng Sương / Thanh Tẩy ngắn)
    private var shieldCooldown: Float = 0
    private let shieldMaxCooldown: Float = 9.5
    private let shieldActiveDuration: Float = 0.62

    // MARK: - Controls (Native SpriteKit Multi-touch)
    private enum SkillButtonKind {
        case dash
        case flicker
        case shield
    }

    private struct SkillButtonVisual {
        let kind: SkillButtonKind
        let center: SIMD2<Float>
        let radius: Float
        let baseColor: UIColor
        let ringNode: SKSpriteNode
        let fillNode: SKSpriteNode
        let titleLabel: SKLabelNode
        let cdLabel: SKLabelNode
        var lastCDText: String = ""
    }

    private var joystickBaseNode: SKSpriteNode!
    private var joystickKnobNode: SKSpriteNode!
    private var joystickTouch: UITouch?
    private var joystickOrigin = SIMD2<Float>(110, 105)
    private var joystickVector = SIMD2<Float>(0, 0)
    private let joystickRadius: Float = 52.0

    private var skillButtons: [SkillButtonVisual] = []
    private var aimTouch: UITouch?
    private var aimingSkill: SkillButtonKind?
    private var aimDirection = SIMD2<Float>(1, 0)
    private var aimIndicatorLine: SKSpriteNode!
    private var aimIndicatorDot: SKSpriteNode!

    // MARK: - Active Simulation State
    private var arenaBounds = CGRect.zero
    private var hazards: [ActiveHazard] = []
    private var activeRings: [(node: SKSpriteNode, elapsed: Float, duration: Float, startScale: CGFloat, endScale: CGFloat)] = []
    private var heroPool: [HeroSkillDefinition] = []
    private var rng = SplitMix64Generator(seed: 1)

    private var lastUpdateTime: TimeInterval = 0
    private var elapsedTime: Float = 0
    private var spawnTimer: Float = 0.8
    private var speedMultiplier: Float = 1.0
    private var score: Int = 0
    private var skillsDodged: Int = 0
    private var nearMissCount: Int = 0
    private var hitsTaken: Int = 0
    private var dodgedByHero: [String: Int] = [:]
    private var hitByHero: [String: Int] = [:]
    private var isGameOver: Bool = false
    private var isExternallyPaused: Bool = false

    // Throttling cache to prevent SwiftUI 60Hz re-renders
    private var publishedScore: Int = -1
    private var publishedSeconds: Int = -1
    private var publishedHP: Int = -1
    private var publishedWave: Int = -1
    private var publishedDodged: Int = -1
    private var lastCalloutTimer: Float = 0

    // Lazy Haptics (only prepared when thermal manager permits)
    private var impactLight: UIImpactFeedbackGenerator?
    private var impactHeavy: UIImpactFeedbackGenerator?

    // MARK: - Init
    init(
        size: CGSize,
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
        super.init(size: size)
        self.scaleMode = .resizeFill
        self.backgroundColor = .black
        // Tắt hoàn toàn Box2D physics world để tiết kiệm CPU
        self.physicsWorld.gravity = .zero
        self.physicsWorld.speed = 0
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Scene Lifecycle

    override func didMove(to view: SKView) {
        super.didMove(to: view)
        view.isMultipleTouchEnabled = true
        setupSceneGraphIfNeeded()
        configureModeParameters()
        layoutForCurrentSize()
        resetMatch()
        SoundEngine.shared.startIfNeeded(enabled: settings.soundEnabled)
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        guard floorSprite != nil, size.width > 100, size.height > 100 else { return }
        layoutForCurrentSize()
    }

    func setExternallyPaused(_ paused: Bool) {
        isExternallyPaused = paused
        if paused {
            joystickTouch = nil
            joystickVector = .zero
            aimTouch = nil
            aimingSkill = nil
            hideAimIndicator()
        } else {
            lastUpdateTime = 0
        }
    }

    func restartGame() {
        isExternallyPaused = false
        resetMatch()
    }

    func refreshVisualPreferences() {
        guard size.width > 100, size.height > 100 else { return }
        let tex = TextureCache.shared.arenaFloorTexture(size: size, oledPureDark: settings.oledPureDark)
        floorSprite?.texture = tex
        let showRing: Bool
        if case .customPractice(let cfg) = mode {
            showRing = cfg.showHitboxGuides
        } else {
            showRing = settings.showHitboxRing
        }
        playerHitboxNode?.isHidden = !showRing
    }

    // MARK: - Setup

    private func setupSceneGraphIfNeeded() {
        guard floorSprite == nil else { return }
        let cache = TextureCache.shared

        let floor = SKSpriteNode(texture: cache.arenaFloorTexture(size: size, oledPureDark: settings.oledPureDark))
        floor.zPosition = 0
        addChild(floor)
        floorSprite = floor

        worldLayer.zPosition = 10
        addChild(worldLayer)

        hudLayer.zPosition = 100
        addChild(hudLayer)

        // Pre-warm Object Pools (tránh cấp phát bộ nhớ trong trận)
        telegraphPool = SpritePool(parent: worldLayer, texture: cache.telegraphCircleRing, zPosition: 15, prewarmCount: 28)
        fillPool = SpritePool(parent: worldLayer, texture: cache.telegraphCircleFill, zPosition: 14, prewarmCount: 24)
        projectilePool = SpritePool(parent: worldLayer, texture: cache.projectileOrb, zPosition: 25, prewarmCount: 36)
        fxPool = SpritePool(parent: worldLayer, texture: cache.glowRing, zPosition: 30, prewarmCount: 14)

        // Player nodes
        playerNode = SKSpriteNode(texture: cache.playerCore)
        playerNode.size = CGSize(width: 34, height: 34)
        playerNode.zPosition = 20
        worldLayer.addChild(playerNode)

        playerHitboxNode = SKSpriteNode(texture: cache.playerHitboxRing)
        playerHitboxNode.size = CGSize(width: CGFloat(playerHitRadius * 2), height: CGFloat(playerHitRadius * 2))
        playerHitboxNode.color = UIColor(red: 0.45, green: 0.95, blue: 1.0, alpha: 1.0)
        playerHitboxNode.colorBlendFactor = 1.0
        playerHitboxNode.zPosition = 21
        worldLayer.addChild(playerHitboxNode)

        playerShieldNode = SKSpriteNode(texture: cache.invulnerableShield)
        playerShieldNode.size = CGSize(width: 52, height: 52)
        playerShieldNode.zPosition = 22
        playerShieldNode.isHidden = true
        worldLayer.addChild(playerShieldNode)

        // Aim indicator for Flicker / Dash drag-aiming
        aimIndicatorLine = SKSpriteNode(texture: cache.solidPixel)
        aimIndicatorLine.anchorPoint = CGPoint(x: 0, y: 0.5)
        aimIndicatorLine.color = UIColor(red: 1.0, green: 0.85, blue: 0.30, alpha: 1.0)
        aimIndicatorLine.colorBlendFactor = 1.0
        aimIndicatorLine.alpha = 0.55
        aimIndicatorLine.zPosition = 18
        aimIndicatorLine.isHidden = true
        worldLayer.addChild(aimIndicatorLine)

        aimIndicatorDot = SKSpriteNode(texture: cache.telegraphCircleRing)
        aimIndicatorDot.size = CGSize(width: 28, height: 28)
        aimIndicatorDot.color = UIColor(red: 1.0, green: 0.85, blue: 0.30, alpha: 1.0)
        aimIndicatorDot.colorBlendFactor = 1.0
        aimIndicatorDot.alpha = 0.85
        aimIndicatorDot.zPosition = 19
        aimIndicatorDot.isHidden = true
        worldLayer.addChild(aimIndicatorDot)

        // Joystick
        joystickBaseNode = SKSpriteNode(texture: cache.joystickBase)
        joystickBaseNode.size = CGSize(width: CGFloat(joystickRadius * 2), height: CGFloat(joystickRadius * 2))
        joystickBaseNode.zPosition = 105
        hudLayer.addChild(joystickBaseNode)

        joystickKnobNode = SKSpriteNode(texture: cache.joystickKnob)
        joystickKnobNode.size = CGSize(width: 44, height: 44)
        joystickKnobNode.zPosition = 106
        hudLayer.addChild(joystickKnobNode)
    }

    private func buildSkillButtons() {
        for btn in skillButtons {
            btn.ringNode.removeFromParent()
            btn.fillNode.removeFromParent()
            btn.titleLabel.removeFromParent()
            btn.cdLabel.removeFromParent()
        }
        skillButtons.removeAll()

        let cache = TextureCache.shared
        let safeRight = Float(size.width) - 58
        let safeBottom: Float = 56

        // Bố cục hình cung chuẩn MOBA góc phải dưới:
        // Lướt (góc phải dưới to nhất), Tốc Biến (phía trên-trái), Băng Sương (bên trái-dưới)
        let specs: [(SkillButtonKind, SIMD2<Float>, Float, UIColor, String)] = [
            (.dash,    SIMD2<Float>(safeRight - 14, safeBottom + 16), 34, UIColor(red: 0.24, green: 0.85, blue: 1.0, alpha: 1.0), "LƯỚT"),
            (.flicker, SIMD2<Float>(safeRight - 84, safeBottom + 66), 30, UIColor(red: 1.0, green: 0.82, blue: 0.24, alpha: 1.0), "T.BIẾN"),
            (.shield,  SIMD2<Float>(safeRight - 96, safeBottom - 4),  28, UIColor(red: 0.78, green: 0.56, blue: 1.0, alpha: 1.0), "MIỄN")
        ]

        for (kind, center, radius, color, title) in specs {
            let diameter = CGFloat(radius * 2)

            let fill = SKSpriteNode(texture: cache.skillButtonReadyFill)
            fill.size = CGSize(width: diameter - 4, height: diameter - 4)
            fill.color = color
            fill.colorBlendFactor = 1.0
            fill.position = CollisionMath.toCGPoint(center)
            fill.zPosition = 104
            hudLayer.addChild(fill)

            let ring = SKSpriteNode(texture: cache.skillButtonOuter)
            ring.size = CGSize(width: diameter, height: diameter)
            ring.color = color
            ring.colorBlendFactor = 1.0
            ring.position = CollisionMath.toCGPoint(center)
            ring.zPosition = 105
            hudLayer.addChild(ring)

            let titleLbl = SKLabelNode(fontNamed: "AvenirNext-Bold")
            titleLbl.text = title
            titleLbl.fontSize = radius >= 32 ? 11.5 : 10.5
            titleLbl.fontColor = .white
            titleLbl.verticalAlignmentMode = .center
            titleLbl.horizontalAlignmentMode = .center
            titleLbl.position = CGPoint(x: CGFloat(center.x), y: CGFloat(center.y) + 1)
            titleLbl.zPosition = 107
            hudLayer.addChild(titleLbl)

            let cdLbl = SKLabelNode(fontNamed: "AvenirNext-Heavy")
            cdLbl.text = ""
            cdLbl.fontSize = 15
            cdLbl.fontColor = .white
            cdLbl.verticalAlignmentMode = .center
            cdLbl.horizontalAlignmentMode = .center
            cdLbl.position = CollisionMath.toCGPoint(center)
            cdLbl.zPosition = 108
            cdLbl.isHidden = true
            hudLayer.addChild(cdLbl)

            skillButtons.append(SkillButtonVisual(
                kind: kind,
                center: center,
                radius: radius,
                baseColor: color,
                ringNode: ring,
                fillNode: fill,
                titleLabel: titleLbl,
                cdLabel: cdLbl
            ))
        }
    }

    private func layoutForCurrentSize() {
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        floorSprite?.position = center
        floorSprite?.size = size
        floorSprite?.texture = TextureCache.shared.arenaFloorTexture(size: size, oledPureDark: settings.oledPureDark)

        // Khung di chuyển thực tế nằm bên trong viền sân
        arenaBounds = CGRect(x: 42, y: 38, width: max(200, size.width - 84), height: max(140, size.height - 96))

        joystickOrigin = SIMD2<Float>(98, 92)
        updateJoystickVisuals(active: false)
        buildSkillButtons()

        playerPos = CollisionMath.clampPoint(
            playerPos == .zero ? SIMD2<Float>(Float(center.x), Float(center.y)) : playerPos,
            minX: Float(arenaBounds.minX),
            maxX: Float(arenaBounds.maxX),
            minY: Float(arenaBounds.minY),
            maxY: Float(arenaBounds.maxY)
        )
        playerNode.position = CollisionMath.toCGPoint(playerPos)
        playerHitboxNode.position = playerNode.position
        playerShieldNode.position = playerNode.position
    }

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

    private func resetMatch() {
        // Trả toàn bộ sprite đang dùng về pool
        for h in hazards {
            releaseHazardSprites(h)
        }
        hazards.removeAll(keepingCapacity: true)

        for ring in activeRings {
            fxPool.release(ring.node)
        }
        activeRings.removeAll(keepingCapacity: true)

        configureModeParameters()

        playerPos = SIMD2<Float>(Float(size.width * 0.5), Float(size.height * 0.5))
        playerFacing = SIMD2<Float>(1, 0)
        hp = maxHP
        invulnTimer = 0.8
        damageFlashTimer = 0
        dashActiveTimer = 0
        dashCooldown = 0
        flickerCooldown = 0
        shieldCooldown = 0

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
        lastCalloutTimer = 0

        joystickTouch = nil
        joystickVector = .zero
        aimTouch = nil
        aimingSkill = nil
        hideAimIndicator()
        updateJoystickVisuals(active: false)
        refreshVisualPreferences()

        playerNode.position = CollisionMath.toCGPoint(playerPos)
        playerNode.alpha = 1.0
        playerHitboxNode.position = playerNode.position
        playerShieldNode.isHidden = true

        publishedScore = -1
        publishedSeconds = -1
        publishedHP = -1
        publishedWave = -1
        publishedDodged = -1

        DispatchQueue.main.async { [weak self] in
            guard let self, let hud = self.hudState else { return }
            hud.maxHP = self.maxHP
            hud.infiniteHP = self.infiniteHP
            hud.isPausedByUser = false
            hud.gameOverSummary = nil
            hud.calloutText = self.mode.shortBadge
        }
        syncHUDIfNeeded(force: true)
        updateSkillButtonVisuals()
    }

    // MARK: - Main Game Loop

    override func update(_ currentTime: TimeInterval) {
        guard !isGameOver, !isExternallyPaused else {
            lastUpdateTime = currentTime
            return
        }

        if lastUpdateTime == 0 {
            lastUpdateTime = currentTime
            return
        }

        // Giới hạn dt để tránh nhảy vị trí khi FPS tự giảm (30/45 FPS Eco mode)
        let rawDT = Float(currentTime - lastUpdateTime)
        lastUpdateTime = currentTime
        let dt = max(0.0001, min(rawDT, 1.0 / 20.0))

        elapsedTime += dt
        updateCooldowns(dt: dt)
        updatePlayer(dt: dt)
        updateSpawner(dt: dt)
        updateHazards(dt: dt)
        updateFXRings(dt: dt)
        updateSkillButtonVisuals()

        if lastCalloutTimer > 0 {
            lastCalloutTimer -= dt
            if lastCalloutTimer <= 0 {
                DispatchQueue.main.async { [weak self] in
                    self?.hudState?.calloutText = ""
                }
            }
        }

        syncHUDIfNeeded(force: false)
    }

    // MARK: - Player Movement & Skills

    private func updateCooldowns(dt: Float) {
        if dashCooldown > 0 { dashCooldown = max(0, dashCooldown - dt) }
        if flickerCooldown > 0 { flickerCooldown = max(0, flickerCooldown - dt) }
        if shieldCooldown > 0 { shieldCooldown = max(0, shieldCooldown - dt) }
        if invulnTimer > 0 { invulnTimer = max(0, invulnTimer - dt) }
        if damageFlashTimer > 0 { damageFlashTimer = max(0, damageFlashTimer - dt) }
    }

    private func updatePlayer(dt: Float) {
        if dashActiveTimer > 0 {
            dashActiveTimer = max(0, dashActiveTimer - dt)
            playerPos += dashDirection * (dashSpeed * dt)
        } else if CollisionMath.lengthSquared(joystickVector) > 0.0025 {
            let dir = joystickVector
            let mag = min(1.0, sqrt(CollisionMath.lengthSquared(dir)))
            let norm = CollisionMath.normalize(dir)
            playerFacing = norm
            playerPos += norm * (playerMoveSpeed * mag * dt)
        }

        playerPos = CollisionMath.clampPoint(
            playerPos,
            minX: Float(arenaBounds.minX) + playerHitRadius,
            maxX: Float(arenaBounds.maxX) - playerHitRadius,
            minY: Float(arenaBounds.minY) + playerHitRadius,
            maxY: Float(arenaBounds.maxY) - playerHitRadius
        )

        let cgPos = CollisionMath.toCGPoint(playerPos)
        playerNode.position = cgPos
        playerHitboxNode.position = cgPos
        playerShieldNode.position = cgPos

        // Hiệu ứng khi đang miễn sát thương (Băng Sương / sau khi dính đòn)
        if invulnTimer > 0 {
            let isShieldActive = shieldCooldown > (shieldMaxCooldown - shieldActiveDuration - 0.1)
            playerShieldNode.isHidden = !isShieldActive
            if isShieldActive {
                playerShieldNode.alpha = 0.92
            }
            if damageFlashTimer > 0 {
                playerNode.alpha = (Int(elapsedTime * 22) % 2 == 0) ? 0.35 : 1.0
            } else {
                playerNode.alpha = 1.0
            }
        } else {
            playerShieldNode.isHidden = true
            playerNode.alpha = 1.0
        }

        if let activeAim = aimingSkill {
            updateAimIndicator(for: activeAim)
        }
    }

    private func triggerDash(direction: SIMD2<Float>) {
        guard dashCooldown <= 0 else { return }
        let dir = CollisionMath.lengthSquared(direction) > 0.01 ? CollisionMath.normalize(direction) : playerFacing
        dashDirection = dir
        playerFacing = dir
        dashActiveTimer = dashDuration
        dashCooldown = dashMaxCooldown

        spawnPulseRing(at: playerPos, color: UIColor(red: 0.25, green: 0.88, blue: 1.0, alpha: 1.0), startScale: 0.35, endScale: 0.95, duration: 0.22)
        SoundEngine.shared.play(.dash, enabled: settings.soundEnabled)
        triggerLightHaptic()
    }

    private func triggerFlicker(direction: SIMD2<Float>) {
        guard flickerCooldown <= 0 else { return }
        let dir = CollisionMath.lengthSquared(direction) > 0.01 ? CollisionMath.normalize(direction) : playerFacing
        playerFacing = dir
        let oldPos = playerPos

        let destination = CollisionMath.clampPoint(
            playerPos + dir * flickerDistance,
            minX: Float(arenaBounds.minX) + playerHitRadius,
            maxX: Float(arenaBounds.maxX) - playerHitRadius,
            minY: Float(arenaBounds.minY) + playerHitRadius,
            maxY: Float(arenaBounds.maxY) - playerHitRadius
        )
        playerPos = destination
        flickerCooldown = flickerMaxCooldown
        // 0.08s miễn sát thương khung hình dịch chuyển giống Tốc Biến
        invulnTimer = max(invulnTimer, 0.08)

        let gold = UIColor(red: 1.0, green: 0.84, blue: 0.25, alpha: 1.0)
        spawnPulseRing(at: oldPos, color: gold, startScale: 0.45, endScale: 0.15, duration: 0.18)
        spawnPulseRing(at: destination, color: gold, startScale: 0.35, endScale: 1.15, duration: 0.24)
        SoundEngine.shared.play(.flicker, enabled: settings.soundEnabled)
        triggerLightHaptic()
    }

    private func triggerShield() {
        guard shieldCooldown <= 0 else { return }
        shieldCooldown = shieldMaxCooldown
        invulnTimer = max(invulnTimer, shieldActiveDuration)
        playerShieldNode.isHidden = false

        spawnPulseRing(at: playerPos, color: UIColor(red: 0.85, green: 0.65, blue: 1.0, alpha: 1.0), startScale: 0.4, endScale: 1.25, duration: 0.28)
        SoundEngine.shared.play(.purify, enabled: settings.soundEnabled)
        triggerLightHaptic()
    }

    // MARK: - Spawner & Difficulty Curve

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
            let baseInterval = max(0.46, 1.24 - Float(wave - 1) * 0.09)
            let jitter = rng.nextFloat(in: -0.10...0.10)
            spawnTimer = max(0.38, baseInterval + jitter)
        }

        // Chọn chiêu phù hợp theo cấp độ sóng
        let eligible: [HeroSkillDefinition]
        if case .customPractice = mode {
            eligible = heroPool
        } else {
            let maxTier = wave == 1 ? 2 : 3
            let filtered = heroPool.filter { $0.difficultyTier <= maxTier }
            eligible = filtered.isEmpty ? heroPool : filtered
        }

        let hero = eligible[rng.nextInt(upperBound: eligible.count)]
        spawnSkill(hero, speedScale: diffScale)

        // Từ Wave 4 trở đi có xác suất ra combo 2 chiêu chồng góc để luyện phản xạ cao cấp
        if case .customPractice = mode {
            return
        }
        if wave >= 4 && hazards.count < 12 && rng.nextFloat(in: 0...1) < min(0.35, Float(wave - 3) * 0.08) {
            let second = eligible[rng.nextInt(upperBound: eligible.count)]
            spawnSkill(second, speedScale: diffScale)
        }
    }

    private func randomPerimeterPoint() -> SIMD2<Float> {
        let margin: Float = 16
        let minX = Float(arenaBounds.minX) - margin
        let maxX = Float(arenaBounds.maxX) + margin
        let minY = Float(arenaBounds.minY) - margin
        let maxY = Float(arenaBounds.maxY) + margin

        let edge = rng.nextInt(upperBound: 4)
        switch edge {
        case 0: return SIMD2<Float>(rng.nextFloat(in: minX...maxX), maxY) // Top
        case 1: return SIMD2<Float>(rng.nextFloat(in: minX...maxX), minY) // Bottom
        case 2: return SIMD2<Float>(minX, rng.nextFloat(in: minY...maxY)) // Left
        default: return SIMD2<Float>(maxX, rng.nextFloat(in: minY...maxY)) // Right
        }
    }

    private func spawnSkill(_ def: HeroSkillDefinition, speedScale: Float) {
        let color = def.color.uiColor
        let tele = max(0.24, def.telegraphDuration / (0.85 + 0.15 * speedScale))
        let spd = def.projectileSpeed * speedScale
        let cache = TextureCache.shared

        // Dự đoán nhẹ hướng chạy của người chơi để chiêu có cảm giác như đối thủ thực
        let leadOffset = joystickVector * rng.nextFloat(in: 12...48)
        let targetEstimate = CollisionMath.clampPoint(
            playerPos + leadOffset,
            minX: Float(arenaBounds.minX) + 30,
            maxX: Float(arenaBounds.maxX) - 30,
            minY: Float(arenaBounds.minY) + 30,
            maxY: Float(arenaBounds.maxY) - 30
        )

        switch def.pattern {
        case .linearShot:
            let origin = randomPerimeterPoint()
            let dir = CollisionMath.normalize(targetEstimate - origin)
            spawnLinearHazard(def: def, origin: origin, dir: dir, speed: spd, telegraph: tele, color: color, countsScore: true)

        case .sniperLock:
            let origin = randomPerimeterPoint()
            let dir = CollisionMath.normalize(playerPos - origin)
            let beamLen = Float(hypot(size.width, size.height))
            let beam = telegraphPool.acquire(texture: cache.solidPixel, color: color, size: CGSize(width: CGFloat(beamLen), height: 3.5), alpha: 0.72)
            beam.anchorPoint = CGPoint(x: 0, y: 0.5)
            beam.position = CollisionMath.toCGPoint(origin)
            beam.zRotation = CGFloat(atan2(dir.y, dir.x))

            let h = ActiveHazard(
                heroID: def.id,
                heroName: def.heroName,
                baseScore: def.baseScore,
                color: color,
                hitRadius: def.hitRadius,
                speed: spd,
                telegraphDuration: tele,
                countsTowardScore: true,
                origin: origin,
                position: origin,
                previousPosition: origin,
                direction: dir,
                behavior: .sniper(lockRatio: 0.62, locked: false),
                telegraphNode: beam
            )
            hazards.append(h)
            SoundEngine.shared.play(.warning, enabled: settings.soundEnabled)

        case .boomerang:
            let origin = randomPerimeterPoint()
            let dir = CollisionMath.normalize(targetEstimate - origin)
            let maxDist = min(Float(size.width) * 0.72, simd_distance(origin, targetEstimate) + 130)
            let beam = telegraphPool.acquire(texture: cache.solidPixel, color: color, size: CGSize(width: CGFloat(maxDist), height: CGFloat(def.hitRadius * 0.9)), alpha: 0.24)
            beam.anchorPoint = CGPoint(x: 0, y: 0.5)
            beam.position = CollisionMath.toCGPoint(origin)
            beam.zRotation = CGFloat(atan2(dir.y, dir.x))

            let h = ActiveHazard(
                heroID: def.id,
                heroName: def.heroName,
                baseScore: def.baseScore,
                color: color,
                hitRadius: def.hitRadius,
                speed: spd,
                telegraphDuration: tele,
                countsTowardScore: true,
                origin: origin,
                position: origin,
                previousPosition: origin,
                direction: dir,
                behavior: .boomerang(maxDistance: maxDist, returning: false, pauseTimer: 0),
                telegraphNode: beam
            )
            hazards.append(h)

        case .multiFan:
            let origin = randomPerimeterPoint()
            let centerDir = CollisionMath.normalize(targetEstimate - origin)
            let baseAngle = atan2(centerDir.y, centerDir.x)
            let spread: Float = (def.id == "natalya_bolts") ? 0.14 : 0.25
            let offsets: [Float] = [-spread, 0, spread]
            for (idx, dAngle) in offsets.enumerated() {
                let a = baseAngle + dAngle
                let dir = SIMD2<Float>(cos(a), sin(a))
                spawnLinearHazard(def: def, origin: origin, dir: dir, speed: spd, telegraph: tele, color: color, countsScore: idx == 1)
            }

        case .delayedCircle, .pulseOrb:
            let dropPos: SIMD2<Float>
            if def.id == "ilumia_global" {
                dropPos = playerPos
            } else {
                dropPos = targetEstimate
            }
            spawnDelayedAoE(def: def, center: dropPos, radius: def.hitRadius, telegraph: tele, color: color, countsScore: true)

        case .mortarChain:
            let moveDir = CollisionMath.lengthSquared(joystickVector) > 0.04
                ? CollisionMath.normalize(joystickVector)
                : playerFacing
            let spacing: Float = 72
            for step in 0..<3 {
                let pos = CollisionMath.clampPoint(
                    playerPos + moveDir * (Float(step) * spacing),
                    minX: Float(arenaBounds.minX) + def.hitRadius,
                    maxX: Float(arenaBounds.maxX) - def.hitRadius,
                    minY: Float(arenaBounds.minY) + def.hitRadius,
                    maxY: Float(arenaBounds.maxY) - def.hitRadius
                )
                spawnDelayedAoE(
                    def: def,
                    center: pos,
                    radius: def.hitRadius,
                    telegraph: tele + Float(step) * 0.24,
                    color: color,
                    countsScore: step == 2
                )
            }

        case .explosiveOrb:
            let origin = randomPerimeterPoint()
            let dir = CollisionMath.normalize(targetEstimate - origin)
            let ring = telegraphPool.acquire(
                texture: cache.telegraphCircleRing,
                color: color,
                size: CGSize(width: CGFloat(def.hitRadius * 2), height: CGFloat(def.hitRadius * 2)),
                alpha: 0.55
            )
            ring.position = CollisionMath.toCGPoint(targetEstimate)

            let h = ActiveHazard(
                heroID: def.id,
                heroName: def.heroName,
                baseScore: def.baseScore,
                color: color,
                hitRadius: 15,
                speed: spd,
                telegraphDuration: tele,
                countsTowardScore: true,
                origin: origin,
                position: origin,
                previousPosition: origin,
                direction: dir,
                behavior: .explosiveOrb(targetPos: targetEstimate, splashRadius: def.hitRadius, detonated: false, blastTimer: 0),
                telegraphNode: ring
            )
            hazards.append(h)

        case .corridorSweep:
            let origin = randomPerimeterPoint()
            let dir = CollisionMath.normalize(targetEstimate - origin)
            let length = Float(hypot(size.width, size.height)) * 0.92
            let halfW = def.hitRadius

            let rectOutline = telegraphPool.acquire(
                texture: cache.solidPixel,
                color: color,
                size: CGSize(width: CGFloat(length), height: CGFloat(halfW * 2)),
                alpha: 0.18
            )
            rectOutline.anchorPoint = CGPoint(x: 0, y: 0.5)
            rectOutline.position = CollisionMath.toCGPoint(origin)
            rectOutline.zRotation = CGFloat(atan2(dir.y, dir.x))

            let fillBar = fillPool.acquire(
                texture: cache.solidPixel,
                color: color,
                size: CGSize(width: CGFloat(length), height: 2),
                alpha: 0.42
            )
            fillBar.anchorPoint = CGPoint(x: 0, y: 0.5)
            fillBar.position = CollisionMath.toCGPoint(origin)
            fillBar.zRotation = CGFloat(atan2(dir.y, dir.x))

            let h = ActiveHazard(
                heroID: def.id,
                heroName: def.heroName,
                baseScore: def.baseScore,
                color: color,
                hitRadius: halfW,
                speed: 0,
                telegraphDuration: tele,
                countsTowardScore: true,
                origin: origin,
                position: origin,
                previousPosition: origin,
                direction: dir,
                behavior: .corridor(length: length, halfWidth: halfW, blastDuration: 0.18),
                telegraphNode: rectOutline,
                fillNode: fillBar
            )
            hazards.append(h)

        case .twinScissorArc:
            // Hai lưỡi cắt cong Cắt Không Gian (Yue) giao nhau đúng tại tiêu điểm gần người chơi
            let origin = randomPerimeterPoint()
            let focal = targetEstimate
            let axis = focal - origin
            let dist = max(140, sqrt(CollisionMath.lengthSquared(axis)))
            let dir = CollisionMath.normalize(axis)
            let perp = SIMD2<Float>(-dir.y, dir.x)
            let mid = (origin + focal) * 0.5
            let bow: Float = min(135, dist * 0.44)
            let travelTime = max(0.42, (dist * 1.18) / max(260, spd))

            // Vòng giao điểm cảnh báo tại tiêu điểm cắt nhau
            let focusRing = telegraphPool.acquire(
                texture: cache.telegraphCircleRing,
                color: color,
                size: CGSize(width: 54, height: 54),
                alpha: 0.85
            )
            focusRing.position = CollisionMath.toCGPoint(focal)

            for (idx, side) in [Float(-1), Float(1)].enumerated() {
                let controlPoint = mid + perp * (bow * side)
                let h = ActiveHazard(
                    heroID: def.id,
                    heroName: def.heroName,
                    baseScore: def.baseScore,
                    color: color,
                    hitRadius: def.hitRadius,
                    speed: spd,
                    telegraphDuration: tele,
                    countsTowardScore: idx == 0,
                    origin: origin,
                    position: origin,
                    previousPosition: origin,
                    direction: dir,
                    behavior: .bezierArc(p0: origin, p1: controlPoint, p2: focal, travelDuration: travelTime, elapsedTravel: 0),
                    telegraphNode: idx == 0 ? focusRing : nil
                )
                hazards.append(h)
            }
        }
    }

    private func spawnLinearHazard(
        def: HeroSkillDefinition,
        origin: SIMD2<Float>,
        dir: SIMD2<Float>,
        speed: Float,
        telegraph: Float,
        color: UIColor,
        countsScore: Bool
    ) {
        let cache = TextureCache.shared
        let beamLen = Float(hypot(size.width, size.height))
        let beam = telegraphPool.acquire(
            texture: cache.solidPixel,
            color: color,
            size: CGSize(width: CGFloat(beamLen), height: CGFloat(def.hitRadius * 0.9)),
            alpha: 0.22
        )
        beam.anchorPoint = CGPoint(x: 0, y: 0.5)
        beam.position = CollisionMath.toCGPoint(origin)
        beam.zRotation = CGFloat(atan2(dir.y, dir.x))

        let h = ActiveHazard(
            heroID: def.id,
            heroName: def.heroName,
            baseScore: def.baseScore,
            color: color,
            hitRadius: def.hitRadius,
            speed: speed,
            telegraphDuration: telegraph,
            countsTowardScore: countsScore,
            origin: origin,
            position: origin,
            previousPosition: origin,
            direction: dir,
            behavior: .linear,
            telegraphNode: beam
        )
        hazards.append(h)
    }

    private func spawnDelayedAoE(
        def: HeroSkillDefinition,
        center: SIMD2<Float>,
        radius: Float,
        telegraph: Float,
        color: UIColor,
        countsScore: Bool
    ) {
        let cache = TextureCache.shared
        let diameter = CGFloat(radius * 2)
        let ring = telegraphPool.acquire(
            texture: cache.telegraphCircleRing,
            color: color,
            size: CGSize(width: diameter, height: diameter),
            alpha: 0.88
        )
        ring.position = CollisionMath.toCGPoint(center)

        let fill = fillPool.acquire(
            texture: cache.telegraphCircleFill,
            color: color,
            size: CGSize(width: diameter, height: diameter),
            alpha: 0.35
        )
        fill.position = CollisionMath.toCGPoint(center)
        fill.xScale = 0.05
        fill.yScale = 0.05

        let h = ActiveHazard(
            heroID: def.id,
            heroName: def.heroName,
            baseScore: def.baseScore,
            color: color,
            hitRadius: radius,
            speed: 0,
            telegraphDuration: telegraph,
            countsTowardScore: countsScore,
            origin: center,
            position: center,
            previousPosition: center,
            direction: SIMD2<Float>(1, 0),
            behavior: .delayedAoE(blastDuration: 0.16),
            telegraphNode: ring,
            fillNode: fill
        )
        hazards.append(h)
    }

    // MARK: - Hazard Simulation & Pure Math Collision

    private func updateHazards(dt: Float) {
        let cache = TextureCache.shared
        let outMargin: Float = 90
        let minX = -outMargin
        let maxX = Float(size.width) + outMargin
        let minY = -outMargin
        let maxY = Float(size.height) + outMargin

        for i in stride(from: hazards.count - 1, through: 0, by: -1) {
            var h = hazards[i]
            h.phaseTimer += dt

            switch h.phase {
            case .telegraph:
                let progress = min(1.0, h.phaseTimer / max(0.05, h.telegraphDuration))
                switch h.behavior {
                case .sniper(let lockRatio, let locked):
                    if !locked && progress < lockRatio {
                        // Bám hướng mềm trước khi khóa tia đỏ
                        let desired = CollisionMath.normalize(playerPos - h.origin)
                        h.direction = CollisionMath.normalize(h.direction + (desired - h.direction) * min(1, dt * 6.5))
                        h.telegraphNode?.zRotation = CGFloat(atan2(h.direction.y, h.direction.x))
                    } else if !locked {
                        h.behavior = .sniper(lockRatio: lockRatio, locked: true)
                        h.telegraphNode?.size.height = 6.5
                        h.telegraphNode?.alpha = 0.98
                    }
                case .delayedAoE:
                    let s = CGFloat(max(0.05, progress))
                    h.fillNode?.xScale = s
                    h.fillNode?.yScale = s
                case .corridor(_, let halfWidth, _):
                    h.fillNode?.size.height = CGFloat(max(2.0, halfWidth * 2.0 * progress))
                default:
                    h.telegraphNode?.alpha = CGFloat(0.20 + 0.35 * progress)
                }

                if h.phaseTimer >= h.telegraphDuration {
                    activateHazard(&h, cache: cache)
                }

            case .active:
                h.previousPosition = h.position

                switch h.behavior {
                case .linear, .sniper:
                    h.position += h.direction * (h.speed * dt)
                    h.mainNode?.position = CollisionMath.toCGPoint(h.position)

                    // Kiểm tra va chạm đoạn quét liên tục (chống xuyên đạn tốc độ cao)
                    let combinedR = playerHitRadius + h.hitRadius
                    let distSq = CollisionMath.distanceSquaredPointToSegment(point: playerPos, segA: h.previousPosition, segB: h.position)
                    evaluateHitOrNearMiss(&h, distanceSquared: distSq, hitThreshold: combinedR)

                    if h.position.x < minX || h.position.x > maxX || h.position.y < minY || h.position.y > maxY {
                        h.phase = .finished
                    }

                case .boomerang(let maxDist, let returning, var pauseTimer):
                    if pauseTimer > 0 {
                        pauseTimer -= dt
                        h.behavior = .boomerang(maxDistance: maxDist, returning: returning, pauseTimer: pauseTimer)
                    } else {
                        let moveDir = returning ? -h.direction : h.direction
                        h.position += moveDir * (h.speed * dt)
                        h.mainNode?.position = CollisionMath.toCGPoint(h.position)
                        h.mainNode?.zRotation += CGFloat(dt * 11.0)

                        if !returning && simd_distance(h.origin, h.position) >= maxDist {
                            pauseTimer = 0.10
                            h.behavior = .boomerang(maxDistance: maxDist, returning: true, pauseTimer: pauseTimer)
                        } else if returning && simd_distance(h.origin, h.position) <= 18 {
                            h.phase = .finished
                        }
                    }

                    let combinedR = playerHitRadius + h.hitRadius
                    let distSq = CollisionMath.distanceSquaredPointToSegment(point: playerPos, segA: h.previousPosition, segB: h.position)
                    evaluateHitOrNearMiss(&h, distanceSquared: distSq, hitThreshold: combinedR)

                case .explosiveOrb(let targetPos, let splashRadius, let detonated, var blastTimer):
                    if !detonated {
                        let toTarget = targetPos - h.position
                        let distToTarget = sqrt(CollisionMath.lengthSquared(toTarget))
                        let step = h.speed * dt
                        if distToTarget <= step {
                            h.position = targetPos
                            blastTimer = 0.16
                            h.behavior = .explosiveOrb(targetPos: targetPos, splashRadius: splashRadius, detonated: true, blastTimer: blastTimer)
                            projectilePool.release(h.mainNode)
                            h.mainNode = nil
                            telegraphPool.release(h.telegraphNode)
                            h.telegraphNode = nil
                            let blast = fillPool.acquire(
                                texture: cache.telegraphCircleFill,
                                color: h.color,
                                size: CGSize(width: CGFloat(splashRadius * 2), height: CGFloat(splashRadius * 2)),
                                alpha: 0.78
                            )
                            blast.position = CollisionMath.toCGPoint(targetPos)
                            h.fillNode = blast
                            spawnPulseRing(at: targetPos, color: h.color, startScale: 0.6, endScale: CGFloat(splashRadius / 34.0), duration: 0.24)
                        } else {
                            h.position += h.direction * step
                            h.mainNode?.position = CollisionMath.toCGPoint(h.position)
                            let combinedR = playerHitRadius + h.hitRadius
                            let distSq = CollisionMath.distanceSquaredPointToSegment(point: playerPos, segA: h.previousPosition, segB: h.position)
                            evaluateHitOrNearMiss(&h, distanceSquared: distSq, hitThreshold: combinedR)
                        }
                    } else {
                        blastTimer -= dt
                        h.behavior = .explosiveOrb(targetPos: targetPos, splashRadius: splashRadius, detonated: true, blastTimer: blastTimer)
                        let distSq = CollisionMath.distanceSquared(playerPos, targetPos)
                        evaluateHitOrNearMiss(&h, distanceSquared: distSq, hitThreshold: playerHitRadius + splashRadius)
                        if blastTimer <= 0 {
                            h.phase = .finished
                        }
                    }

                case .delayedAoE(let blastDuration):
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
                    h.mainNode?.position = CollisionMath.toCGPoint(h.position)
                    h.mainNode?.zRotation = CGFloat(atan2(tangent.y, tangent.x))
                    h.behavior = .bezierArc(p0: p0, p1: p1, p2: p2, travelDuration: travelDuration, elapsedTravel: elapsedTravel)

                    let distSq = CollisionMath.distanceSquaredPointToSegment(point: playerPos, segA: h.previousPosition, segB: h.position)
                    evaluateHitOrNearMiss(&h, distanceSquared: distSq, hitThreshold: playerHitRadius + h.hitRadius)

                    if t >= 1.0 {
                        spawnPulseRing(at: p2, color: h.color, startScale: 0.25, endScale: 0.78, duration: 0.18)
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

    private func activateHazard(_ h: inout ActiveHazard, cache: TextureCache) {
        h.phase = .active
        h.phaseTimer = 0
        h.previousPosition = h.position

        switch h.behavior {
        case .linear, .sniper:
            telegraphPool.release(h.telegraphNode)
            h.telegraphNode = nil
            let isOrb = (h.heroID == "raz_fireball")
            let tex = isOrb ? cache.projectileOrb : cache.projectileBolt
            let sz = isOrb
                ? CGSize(width: CGFloat(h.hitRadius * 2.3), height: CGFloat(h.hitRadius * 2.3))
                : CGSize(width: CGFloat(h.hitRadius * 3.6), height: CGFloat(h.hitRadius * 1.7))
            let node = projectilePool.acquire(texture: tex, color: h.color, size: sz, alpha: 1.0)
            node.position = CollisionMath.toCGPoint(h.position)
            node.zRotation = CGFloat(atan2(h.direction.y, h.direction.x))
            h.mainNode = node

        case .boomerang:
            telegraphPool.release(h.telegraphNode)
            h.telegraphNode = nil
            let node = projectilePool.acquire(
                texture: cache.projectileCrescent,
                color: h.color,
                size: CGSize(width: CGFloat(h.hitRadius * 2.3), height: CGFloat(h.hitRadius * 2.3)),
                alpha: 1.0
            )
            node.position = CollisionMath.toCGPoint(h.position)
            h.mainNode = node

        case .explosiveOrb:
            let node = projectilePool.acquire(
                texture: cache.projectileOrb,
                color: h.color,
                size: CGSize(width: 34, height: 34),
                alpha: 1.0
            )
            node.position = CollisionMath.toCGPoint(h.position)
            h.mainNode = node

        case .delayedAoE:
            h.fillNode?.xScale = 1.0
            h.fillNode?.yScale = 1.0
            h.fillNode?.alpha = 0.82
            spawnPulseRing(at: h.position, color: h.color, startScale: 0.75, endScale: CGFloat(h.hitRadius / 36.0), duration: 0.22)

        case .corridor(_, let halfWidth, _):
            h.telegraphNode?.alpha = 0.90
            h.fillNode?.size.height = CGFloat(halfWidth * 2.0)
            h.fillNode?.alpha = 0.88

        case .bezierArc:
            telegraphPool.release(h.telegraphNode)
            h.telegraphNode = nil
            let node = projectilePool.acquire(
                texture: cache.projectileCrescent,
                color: h.color,
                size: CGSize(width: CGFloat(h.hitRadius * 2.4), height: CGFloat(h.hitRadius * 2.4)),
                alpha: 1.0
            )
            node.position = CollisionMath.toCGPoint(h.position)
            h.mainNode = node
        }
    }

    private func evaluateHitOrNearMiss(_ h: inout ActiveHazard, distanceSquared: Float, hitThreshold: Float) {
        if distanceSquared <= hitThreshold * hitThreshold {
            registerPlayerHit(&h)
        } else {
            let nearThreshold = hitThreshold + 16.0
            if distanceSquared <= nearThreshold * nearThreshold {
                h.triggeredNearMiss = true
            }
        }
    }

    private func registerPlayerHit(_ h: inout ActiveHazard) {
        guard !h.hasHitPlayer else { return }
        h.hasHitPlayer = true

        // Nếu đang trong khung miễn sát thương (Băng Sương / Tốc Biến / sau khi vừa dính) -> Né thành công!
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
        spawnPulseRing(at: playerPos, color: UIColor(red: 1.0, green: 0.25, blue: 0.30, alpha: 1.0), startScale: 0.3, endScale: 1.35, duration: 0.28)
        showCallout("Trúng chiêu \(h.heroName)!")

        if !infiniteHP {
            hp = max(0, hp - 1)
            if hp == 0 {
                finishMatch()
            }
        }
    }

    private func completeHazard(_ h: ActiveHazard) {
        releaseHazardSprites(h)

        guard !isGameOver, h.countsTowardScore, !h.hasHitPlayer else { return }
        skillsDodged += 1
        dodgedByHero[h.heroID, default: 0] += 1

        var earned = h.baseScore
        if h.triggeredNearMiss {
            nearMissCount += 1
            earned += 20
            SoundEngine.shared.play(.nearMiss, enabled: settings.soundEnabled)
            if thermal.allowSecondaryEffects {
                spawnPulseRing(at: playerPos, color: UIColor(red: 1.0, green: 0.90, blue: 0.32, alpha: 1.0), startScale: 0.45, endScale: 0.95, duration: 0.20)
            }
            showCallout("Né sát nút \(h.heroName)! +20")
        }
        score += earned
    }

    private func releaseHazardSprites(_ h: ActiveHazard) {
        projectilePool.release(h.mainNode)
        telegraphPool.release(h.telegraphNode)
        fillPool.release(h.fillNode)
    }

    // MARK: - Lightweight Pooled FX Rings

    private func spawnPulseRing(at pos: SIMD2<Float>, color: UIColor, startScale: CGFloat, endScale: CGFloat, duration: Float) {
        // Khi máy ấm/Eco mode, giới hạn số vòng hiệu ứng đồng thời để giữ GPU cực mát
        let maxRings = thermal.allowSecondaryEffects ? 10 : 4
        guard activeRings.count < maxRings else { return }

        let node = fxPool.acquire(texture: TextureCache.shared.glowRing, color: color, size: CGSize(width: 72, height: 72), alpha: 0.78)
        node.position = CollisionMath.toCGPoint(pos)
        node.xScale = startScale
        node.yScale = startScale
        activeRings.append((node, 0, duration, startScale, endScale))
    }

    private func updateFXRings(dt: Float) {
        for i in stride(from: activeRings.count - 1, through: 0, by: -1) {
            var item = activeRings[i]
            item.elapsed += dt
            let t = min(1.0, item.elapsed / max(0.05, item.duration))
            let scale = item.startScale + (item.endScale - item.startScale) * CGFloat(t)
            item.node.xScale = scale
            item.node.yScale = scale
            item.node.alpha = CGFloat((1.0 - t) * 0.78)

            if item.elapsed >= item.duration {
                fxPool.release(item.node)
                activeRings.remove(at: i)
            } else {
                activeRings[i] = item
            }
        }
    }

    // MARK: - Match Completion & Throttled HUD Sync

    private func finishMatch() {
        isGameOver = true
        joystickTouch = nil
        joystickVector = .zero
        aimTouch = nil
        aimingSkill = nil
        hideAimIndicator()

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

    private func showCallout(_ text: String) {
        lastCalloutTimer = 1.15
        DispatchQueue.main.async { [weak self] in
            self?.hudState?.calloutText = text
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

    // MARK: - Skill Button Visuals & Aim Indicator

    private func updateSkillButtonVisuals() {
        for i in 0..<skillButtons.count {
            let cd: Float
            switch skillButtons[i].kind {
            case .dash: cd = dashCooldown
            case .flicker: cd = flickerCooldown
            case .shield: cd = shieldCooldown
            }

            if cd > 0.05 {
                let text = cd >= 1.0 ? String(format: "%.0f", ceil(cd)) : String(format: "%.1f", cd)
                if skillButtons[i].lastCDText != text {
                    skillButtons[i].lastCDText = text
                    skillButtons[i].cdLabel.text = text
                }
                skillButtons[i].cdLabel.isHidden = false
                skillButtons[i].titleLabel.alpha = 0.28
                skillButtons[i].ringNode.alpha = 0.38
                skillButtons[i].fillNode.texture = TextureCache.shared.skillButtonCooldownFill
                skillButtons[i].fillNode.color = .black
            } else {
                if !skillButtons[i].lastCDText.isEmpty {
                    skillButtons[i].lastCDText = ""
                    skillButtons[i].cdLabel.text = ""
                }
                skillButtons[i].cdLabel.isHidden = true
                skillButtons[i].titleLabel.alpha = 1.0
                skillButtons[i].ringNode.alpha = 0.95
                skillButtons[i].fillNode.texture = TextureCache.shared.skillButtonReadyFill
                skillButtons[i].fillNode.color = skillButtons[i].baseColor
            }
        }
    }

    private func updateAimIndicator(for kind: SkillButtonKind) {
        let range: Float = (kind == .flicker) ? flickerDistance : (dashSpeed * dashDuration)
        let dir = CollisionMath.normalize(aimDirection)
        let target = CollisionMath.clampPoint(
            playerPos + dir * range,
            minX: Float(arenaBounds.minX) + playerHitRadius,
            maxX: Float(arenaBounds.maxX) - playerHitRadius,
            minY: Float(arenaBounds.minY) + playerHitRadius,
            maxY: Float(arenaBounds.maxY) - playerHitRadius
        )
        let delta = target - playerPos
        let dist = sqrt(CollisionMath.lengthSquared(delta))

        aimIndicatorLine.isHidden = false
        aimIndicatorLine.position = CollisionMath.toCGPoint(playerPos)
        aimIndicatorLine.size = CGSize(width: CGFloat(dist), height: 4)
        aimIndicatorLine.zRotation = CGFloat(atan2(delta.y, delta.x))

        aimIndicatorDot.isHidden = false
        aimIndicatorDot.position = CollisionMath.toCGPoint(target)
    }

    private func hideAimIndicator() {
        aimIndicatorLine?.isHidden = true
        aimIndicatorDot?.isHidden = true
    }

    private func updateJoystickVisuals(active: Bool) {
        joystickBaseNode.position = CollisionMath.toCGPoint(joystickOrigin)
        joystickBaseNode.alpha = active ? 0.95 : (settings.joystickStyle == .fixed ? 0.50 : 0.25)
        let knobPos = joystickOrigin + joystickVector * joystickRadius
        joystickKnobNode.position = CollisionMath.toCGPoint(knobPos)
        joystickKnobNode.alpha = active ? 0.98 : (settings.joystickStyle == .fixed ? 0.55 : 0.30)
    }

    // MARK: - Multi-Touch Handling (Left Thumb Joystick + Right Thumb Aimable Skills)

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isGameOver, !isExternallyPaused else { return }

        for touch in touches {
            let p = CollisionMath.toSIMD(touch.location(in: self))

            // 1. Kiểm tra chạm các nút kỹ năng bên phải trước
            if aimTouch == nil, let hitBtn = skillButtons.first(where: {
                CollisionMath.distanceSquared(p, $0.center) <= ($0.radius + 14) * ($0.radius + 14)
            }) {
                if hitBtn.kind == .shield {
                    triggerShield()
                } else {
                    aimTouch = touch
                    aimingSkill = hitBtn.kind
                    aimDirection = playerFacing
                    updateAimIndicator(for: hitBtn.kind)
                }
                continue
            }

            // 2. Nửa trái màn hình điều khiển Joystick
            if joystickTouch == nil && p.x < Float(size.width) * 0.56 {
                joystickTouch = touch
                if settings.joystickStyle == .floating {
                    joystickOrigin = CollisionMath.clampPoint(
                        p,
                        minX: 68,
                        maxX: Float(size.width) * 0.44,
                        minY: 64,
                        maxY: Float(size.height) - 86
                    )
                    joystickVector = .zero
                } else {
                    updateJoystickVector(touchPos: p)
                }
                updateJoystickVisuals(active: true)
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isGameOver, !isExternallyPaused else { return }

        for touch in touches {
            let p = CollisionMath.toSIMD(touch.location(in: self))

            if touch === joystickTouch {
                updateJoystickVector(touchPos: p)
                updateJoystickVisuals(active: true)
            } else if touch === aimTouch, let kind = aimingSkill,
                      let btn = skillButtons.first(where: { $0.kind == kind }) {
                let delta = p - btn.center
                if CollisionMath.lengthSquared(delta) > 100 {
                    aimDirection = CollisionMath.normalize(delta)
                } else {
                    aimDirection = playerFacing
                }
                updateAimIndicator(for: kind)
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        handleTouchFinish(touches, cancelled: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        handleTouchFinish(touches, cancelled: true)
    }

    private func handleTouchFinish(_ touches: Set<UITouch>, cancelled: Bool) {
        for touch in touches {
            if touch === joystickTouch {
                joystickTouch = nil
                joystickVector = .zero
                updateJoystickVisuals(active: false)
            } else if touch === aimTouch {
                let kind = aimingSkill
                let dir = aimDirection
                aimTouch = nil
                aimingSkill = nil
                hideAimIndicator()

                if !cancelled, !isGameOver, !isExternallyPaused, let kind {
                    switch kind {
                    case .dash: triggerDash(direction: dir)
                    case .flicker: triggerFlicker(direction: dir)
                    case .shield: triggerShield()
                    }
                }
            }
        }
    }

    private func updateJoystickVector(touchPos: SIMD2<Float>) {
        let delta = touchPos - joystickOrigin
        let dist = sqrt(CollisionMath.lengthSquared(delta))
        if dist < 5.0 {
            joystickVector = .zero
        } else {
            let clamped = min(dist, joystickRadius) / joystickRadius
            joystickVector = (delta / dist) * clamped
        }
    }

    // MARK: - Thermal-Aware Haptics

    private func triggerLightHaptic() {
        guard thermal.allowHapticsNow else { return }
        if impactLight == nil {
            impactLight = UIImpactFeedbackGenerator(style: .light)
        }
        impactLight?.impactOccurred(intensity: 0.7)
    }

    private func triggerHeavyHaptic() {
        guard thermal.allowHapticsNow else { return }
        if impactHeavy == nil {
            impactHeavy = UIImpactFeedbackGenerator(style: .medium)
        }
        impactHeavy?.impactOccurred(intensity: 0.85)
    }
}
