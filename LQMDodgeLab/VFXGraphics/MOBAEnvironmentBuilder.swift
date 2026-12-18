import SceneKit
import UIKit
import Combine
import simd

/// Bộ dựng Ánh sáng Stylized MOBA & Bản đồ Đường Giữa (Mid-Lane) tỉ lệ thực 1:1 mét (1.0 đơn vị SceneKit = 1.0m).
/// Tự động theo dõi `ThermalManager` để tắt bóng đổ mềm (`castsShadow = false`) ngay khi thiết bị ấm hoặc bật Eco/Low Power.
final class MOBAEnvironmentBuilder {
    static let shared = MOBAEnvironmentBuilder()

    // MARK: - Shared 1:1 Meter World Contract Constants

    /// Trục dọc Đường Giữa (45° từ Tây-Nam `(-X, +Z)` sang Đông-Bắc `(+X, -Z)`).
    static let laneAxis = SIMD2<Float>(0.70710677, -0.70710677)

    /// Trục vuông góc Đường Sông (từ Đông-Nam `(+X, +Z)` sang Tây-Bắc `(-X, -Z)`).
    static let riverAxis = SIMD2<Float>(-0.70710677, -0.70710677)

    /// Góc Yaw xoay trục `+Z` cục bộ trùng khít với `laneAxis` (và trục `+X` cục bộ trùng khít với `riverAxis`).
    static let laneYaw: Float = atan2(laneAxis.x, laneAxis.y) // 3π / 4 (135°)

    static let laneWidth: Float = 8.6
    static let halfLaneWidth: Float = 4.3
    static let towerDistance: Float = 25.0
    static let blueTowerAlong: Float = -12.5
    static let redTowerAlong: Float = 12.5
    static let towerCollisionRadius: Float = 1.15
    static let towerTotalHeight: Float = 3.82
    static let riverOpeningWidth: Float = 6.0
    static let halfRiverOpening: Float = 3.0
    static let riverWalkableHalfSpan: Float = 7.6
    static let brushRadius: Float = 1.25

    /// Bốn tọa độ Bụi Cỏ Ven Sông chuẩn `(along: ±2.2m, across: ±4.8m)`.
    static let brushLaneCoordinates: [(along: Float, across: Float)] = [
        (along: -2.2, across: -4.8),
        (along: -2.2, across:  4.8),
        (along:  2.2, across: -4.8),
        (along:  2.2, across:  4.8)
    ]

    @inline(__always)
    static func laneToWorld(along: Float, across: Float) -> SIMD2<Float> {
        along * laneAxis + across * riverAxis
    }

    @inline(__always)
    static func worldToLane(_ worldXZ: SIMD2<Float>) -> (along: Float, across: Float) {
        (along: simd_dot(worldXZ, laneAxis), across: simd_dot(worldXZ, riverAxis))
    }

    // MARK: - Active Scene References & Thermal Binding

    private weak var activeSunLight: SCNLight?
    private weak var activeSkyLight: SCNLight?
    private weak var activeAmbientLight: SCNLight?
    private weak var activeBounceLight: SCNLight?
    private weak var activeEnvironmentContainer: SCNNode?
    private weak var activeProceduralTerrainNode: SCNNode?
    private weak var activeRiverWaterMaterial: SCNMaterial?

    private var brushClusterNodes: [(centerXZ: SIMD2<Float>, node: SCNNode, isRustling: Bool)] = []
    private var requestedSoftShadows: Bool = true
    private var riverScrollOffset: Float = 0
    private var thermalCancellables = Set<AnyCancellable>()

    // Cached Procedural Textures
    private var cachedRoadTextureDark: UIImage?
    private var cachedRoadTextureLight: UIImage?
    private var cachedRiverWaterTexture: UIImage?
    private var cachedBrushPadTexture: UIImage?
    private var cachedTowerRangeTexture: UIImage?

    init() {}

    // MARK: - Public Entry Point

    /// Dựng trọn bộ Ánh sáng Stylized MOBA (Sunlight + Hemisphere Sky/Earth Bounce) và Chiến trường Đường Giữa 1:1m.
    @discardableResult
    func buildMidLaneScene(
        in root: SCNNode,
        oledPureDark: Bool,
        allowSoftShadows: Bool = true,
        thermal: ThermalManager = .shared,
        settings: PerformanceSettings = .shared
    ) -> SCNNode {
        // Xóa container cũ nếu rebuild
        if let old = root.childNode(withName: "moba_midlane_environment_root", recursively: false) {
            old.removeFromParentNode()
        }
        brushClusterNodes.removeAll(keepingCapacity: true)
        requestedSoftShadows = allowSoftShadows

        let envRoot = SCNNode()
        envRoot.name = "moba_midlane_environment_root"
        root.addChildNode(envRoot)
        activeEnvironmentContainer = envRoot

        // 1. Dựng hệ thống ánh sáng Stylized MOBA + tự động khóa shadow theo nhiệt độ iPhone
        buildStylizedMOBALighting(
            in: envRoot,
            oledPureDark: oledPureDark,
            allowSoftShadows: allowSoftShadows,
            thermal: thermal,
            settings: settings
        )

        // 2. Dựng địa hình 3D Đường Giữa 1:1m (có thể ẩn riêng nếu người dùng nạp custom `map.glb`)
        let terrainRoot = SCNNode()
        terrainRoot.name = "moba_procedural_terrain_root"
        envRoot.addChildNode(terrainRoot)
        activeProceduralTerrainNode = terrainRoot

        buildAbyssAndRiverChannel(in: terrainRoot, oledPureDark: oledPureDark)
        buildPavedMidLaneRoad(in: terrainRoot, oledPureDark: oledPureDark)
        buildSculptedSideStoneWalls(in: terrainRoot, oledPureDark: oledPureDark)
        buildMidLaneTier1Towers(in: terrainRoot)
        buildFourRiverGrassBrushes(in: terrainRoot)
        buildOuterJungleForestAndCliffs(in: terrainRoot)

        return envRoot
    }

    /// Cập nhật bảng màu Sáng / Tối OLED và trạng thái bóng đổ mà không cần dựng lại hình học 3D.
    func updateThemeAndShadowPolicy(
        in root: SCNNode,
        oledPureDark: Bool,
        allowSoftShadows: Bool,
        thermal: ThermalManager = .shared,
        settings: PerformanceSettings = .shared
    ) {
        requestedSoftShadows = allowSoftShadows
        syncThermalShadowState(thermal: thermal, settings: settings)

        activeSkyLight?.intensity = oledPureDark ? 300 : 365
        activeAmbientLight?.intensity = oledPureDark ? 345 : 425
        activeBounceLight?.intensity = oledPureDark ? 195 : 235

        if let roadNode = root.childNode(withName: "moba_midlane_road_slab", recursively: true),
           let box = roadNode.geometry as? SCNBox,
           box.materials.count >= 5 {
            box.materials[4].diffuse.contents = midLaneRoadTexture(oledPureDark: oledPureDark)
        }
    }

    /// Cho phép ẩn/hiện địa hình procedural khi `@asset-loader` nạp thành công bản đồ `map.glb` bên ngoài,
    /// trong khi vẫn giữ nguyên hệ thống ánh sáng mặt trời & bán cầu MOBA.
    func setProceduralTerrainHidden(_ hidden: Bool) {
        activeProceduralTerrainNode?.isHidden = hidden
    }

    /// Cập nhật dòng chảy sông gợn sóng & hiệu ứng rung lá bụi cỏ khi tướng đi vào vùng `radius = 1.25m` (0 cấp phát RAM).
    func updateEnvironment(dt: Float, heroWorldXZ: SIMD2<Float>? = nil, heroVisualNode: SCNNode? = nil) {
        // Trượt nhẹ UV mặt nước sông tạo hiệu ứng dòng chảy ngọc bích
        if let waterMat = activeRiverWaterMaterial {
            riverScrollOffset += dt * 0.085
            if riverScrollOffset > 10.0 { riverScrollOffset -= 10.0 }
            let tx = riverScrollOffset
            let ty = sin(riverScrollOffset * 2.4) * 0.03
            waterMat.diffuse.contentsTransform = SCNMatrix4MakeTranslation(tx, ty, 0)
        }

        let stealthThresholdSq = (Self.brushRadius + 0.24) * (Self.brushRadius + 0.24)
        var insideAnyBrush = false

        for idx in brushClusterNodes.indices {
            let entry = brushClusterNodes[idx]
            let isInside: Bool
            if let heroPos = heroWorldXZ {
                let distSq = CollisionMath.distanceSquared(heroPos, entry.centerXZ)
                isInside = distSq <= stealthThresholdSq
            } else {
                isInside = false
            }

            if isInside {
                insideAnyBrush = true
                let sway = sin(riverScrollOffset * 42.0) * 0.065
                entry.node.eulerAngles.z = sway
                entry.node.eulerAngles.x = cos(riverScrollOffset * 34.0) * 0.045
                brushClusterNodes[idx].isRustling = true
            } else {
                // Nhịp gió nhẹ liên tục trên tán cỏ 3D (0 cấp phát RAM)
                let phase = riverScrollOffset * 9.5 + Float(idx) * 1.45
                entry.node.eulerAngles.z = sin(phase) * 0.022
                entry.node.eulerAngles.x = cos(phase * 0.8) * 0.014
                if entry.isRustling {
                    brushClusterNodes[idx].isRustling = false
                }
            }
        }

        // Hiệu ứng tàng hình bán trong suốt đặc trưng của Liên Quân khi đứng trong bụi cỏ ven sông
        if heroWorldXZ != nil, let heroNode = heroVisualNode {
            let desiredOpacity: CGFloat = insideAnyBrush ? 0.64 : 1.0
            if abs(heroNode.opacity - desiredOpacity) > 0.02 {
                heroNode.opacity = desiredOpacity
            }
        }
    }

    /// Kiểm tra điều kiện bật bóng đổ mềm: CHỈ bật khi được phép, máy đang `.cool`, không Low Power và không ở chế độ Eco.
    static func shouldEnableSoftShadows(
        allowSoftShadows: Bool,
        thermal: ThermalManager,
        settings: PerformanceSettings
    ) -> Bool {
        guard allowSoftShadows else { return false }
        guard settings.thermalProfile != .ecoCool else { return false }
        guard !thermal.isLowPowerMode else { return false }
        return thermal.thermalLevel == .cool
    }

    // MARK: - 1. Stylized MOBA Lighting (Golden Sun + Hemisphere Sky/Ground)

    private func buildStylizedMOBALighting(
        in parent: SCNNode,
        oledPureDark: Bool,
        allowSoftShadows: Bool,
        thermal: ThermalManager,
        settings: PerformanceSettings
    ) {
        let lightGroup = SCNNode()
        lightGroup.name = "moba_lighting_rig"
        parent.addChildNode(lightGroup)

        // A. Mặt trời Directional vàng ấm chuẩn Arena of Valor (~1050 intensity)
        let sun = SCNLight()
        sun.type = .directional
        sun.intensity = 1050
        sun.color = UIColor(red: 1.00, green: 0.94, blue: 0.83, alpha: 1.0)
        sun.shadowMode = .deferred
        sun.shadowSampleCount = 4
        sun.shadowMapSize = CGSize(width: 1024, height: 1024)
        sun.shadowRadius = 2.5
        sun.shadowBias = 0.0045
        sun.orthographicScale = 16.5
        sun.zNear = 1.0
        sun.zFar = 48.0
        sun.shadowColor = UIColor(red: 0.04, green: 0.08, blue: 0.16, alpha: 0.44)
        sun.castsShadow = Self.shouldEnableSoftShadows(
            allowSoftShadows: allowSoftShadows,
            thermal: thermal,
            settings: settings
        )

        let sunNode = SCNNode()
        sunNode.name = "moba_directional_sun"
        sunNode.light = sun
        // Chiếu xiên ~54° từ hướng Tây-Nam-Nam tạo khối rõ nét cho tướng 1.8m, trụ 3.8m và vách đá
        sunNode.position = SCNVector3(-6.0, 22.0, 10.0)
        sunNode.eulerAngles = SCNVector3(-Float.pi * 0.31, Float.pi * 0.19, 0)
        lightGroup.addChildNode(sunNode)
        activeSunLight = sun

        // B. Hemisphere Sky Top Fill (ánh sáng trời xanh dịu chiếu thẳng từ đỉnh thiên cầu xuống)
        let skyFill = SCNLight()
        skyFill.type = .directional
        skyFill.intensity = oledPureDark ? 300 : 365
        skyFill.color = UIColor(red: 0.54, green: 0.76, blue: 1.00, alpha: 1.0)
        skyFill.castsShadow = false

        let skyNode = SCNNode()
        skyNode.name = "moba_hemisphere_sky"
        skyNode.light = skyFill
        skyNode.eulerAngles = SCNVector3(-Float.pi * 0.5, 0, 0)
        lightGroup.addChildNode(skyNode)
        activeSkyLight = skyFill

        // C. Ambient Fill nền xanh lam thẫm giữ chi tiết vùng tối
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = oledPureDark ? 345 : 425
        ambient.color = UIColor(red: 0.46, green: 0.63, blue: 0.88, alpha: 1.0)

        let ambientNode = SCNNode()
        ambientNode.name = "moba_hemisphere_ambient"
        ambientNode.light = ambient
        lightGroup.addChildNode(ambientNode)
        activeAmbientLight = ambient

        // D. Hemisphere Upward Earth/Jade Bounce (ánh sáng phản xạ ấm từ mặt đường đá & sông ngọc hắt nhẹ từ dưới lên)
        let bounce = SCNLight()
        bounce.type = .directional
        bounce.intensity = oledPureDark ? 195 : 235
        bounce.color = UIColor(red: 0.78, green: 0.67, blue: 0.48, alpha: 1.0)
        bounce.castsShadow = false

        let bounceNode = SCNNode()
        bounceNode.name = "moba_hemisphere_ground_bounce"
        bounceNode.light = bounce
        bounceNode.eulerAngles = SCNVector3(Float.pi * 0.38, Self.laneYaw, 0)
        lightGroup.addChildNode(bounceNode)
        activeBounceLight = bounce

        // E. Tự động lắng nghe ThermalManager để ngắt shadow map ngay khi iPhone ấm lên
        bindThermalShadowProtection(thermal: thermal, settings: settings)
    }

    private func bindThermalShadowProtection(thermal: ThermalManager, settings: PerformanceSettings) {
        thermalCancellables.removeAll()

        thermal.$thermalLevel
            .combineLatest(thermal.$isLowPowerMode, settings.$thermalProfile)
            .receive(on: RunLoop.main)
            .sink { [weak self, weak thermal, weak settings] _, _, _ in
                guard let self, let thermal, let settings else { return }
                self.syncThermalShadowState(thermal: thermal, settings: settings)
            }
            .store(in: &thermalCancellables)
    }

    func syncThermalShadowState(
        thermal: ThermalManager = .shared,
        settings: PerformanceSettings = .shared
    ) {
        let shouldCast = Self.shouldEnableSoftShadows(
            allowSoftShadows: requestedSoftShadows,
            thermal: thermal,
            settings: settings
        )
        if activeSunLight?.castsShadow != shouldCast {
            activeSunLight?.castsShadow = shouldCast
        }
    }

    // MARK: - 2. River Channel & Surrounding Terrain

    private func buildAbyssAndRiverChannel(in parent: SCNNode, oledPureDark: Bool) {
        // Thềm địa hình rừng thẳm bên dưới đấu trường (y = -0.15m) để không bao giờ lộ khoảng trống rỗng
        let backdropGeo = SCNBox(width: 44.0, height: 0.40, length: 44.0, chamferRadius: 0)
        let backdropMat = SCNMaterial()
        backdropMat.lightingModel = .lambert
        backdropMat.diffuse.contents = oledPureDark
            ? UIColor(red: 0.035, green: 0.055, blue: 0.095, alpha: 1.0)
            : UIColor(red: 0.065, green: 0.100, blue: 0.160, alpha: 1.0)
        backdropGeo.materials = [backdropMat]

        let backdropNode = SCNNode(geometry: backdropGeo)
        backdropNode.name = "moba_jungle_backdrop"
        backdropNode.position = SCNVector3(0, -0.35, 0)
        backdropNode.eulerAngles.y = Self.laneYaw
        backdropNode.castsShadow = false
        parent.addChildNode(backdropNode)

        // Lòng sông đá cổ (width dọc riverAxis = 34m, length dọc laneAxis = 6.4m, mặt trên tại y = -0.085m)
        let riverBedGeo = SCNBox(width: 34.0, height: 0.22, length: 6.45, chamferRadius: 0.04)
        let riverBedMat = SCNMaterial()
        riverBedMat.lightingModel = .lambert
        riverBedMat.diffuse.contents = UIColor(red: 0.06, green: 0.18, blue: 0.25, alpha: 1.0)
        riverBedGeo.materials = [riverBedMat]

        let riverBedNode = SCNNode(geometry: riverBedGeo)
        riverBedNode.name = "moba_river_bed"
        riverBedNode.position = SCNVector3(0, -0.195, 0)
        riverBedNode.eulerAngles.y = Self.laneYaw
        riverBedNode.castsShadow = false
        parent.addChildNode(riverBedNode)

        // Mặt nước sông Ngọc Bích lấp lánh (y = -0.014m) chảy ngang qua khoảng mở sông 6.0m hai bên NW & SE
        let waterPlane = SCNPlane(width: 34.0, height: 6.20)
        let waterMat = SCNMaterial()
        waterMat.lightingModel = .blinn
        waterMat.diffuse.contents = riverWaterTexture()
        waterMat.diffuse.wrapS = .repeat
        waterMat.diffuse.wrapT = .repeat
        waterMat.specular.contents = UIColor(red: 0.72, green: 0.96, blue: 1.0, alpha: 0.85)
        waterMat.shininess = 0.75
        waterMat.emission.contents = UIColor(red: 0.06, green: 0.30, blue: 0.38, alpha: 0.35)
        waterMat.transparency = 0.86
        waterMat.writesToDepthBuffer = true
        waterPlane.materials = [waterMat]
        activeRiverWaterMaterial = waterMat

        let waterNode = SCNNode(geometry: waterPlane)
        waterNode.name = "moba_river_water_surface"
        waterNode.position = SCNVector3(0, -0.014, 0)
        waterNode.eulerAngles = SCNVector3(-Float.pi * 0.5, Self.laneYaw, 0)
        waterNode.castsShadow = false
        parent.addChildNode(waterNode)

        // Bờ đá tự nhiên chắn ngoài giới hạn sông walkable (`abs(across) = 7.8m`) để định hình túi sông rõ ràng
        let hasBundledRocks = LocalModelLoader.shared.loadMapPropNode(stem: "prop_rock_group") != nil

        let outerBankMat = SCNMaterial()
        outerBankMat.lightingModel = .blinn
        outerBankMat.diffuse.contents = UIColor(red: 0.13, green: 0.20, blue: 0.28, alpha: 1.0)
        outerBankMat.specular.contents = UIColor(white: 0.22, alpha: 1.0)

        let crystalAccentMat = SCNMaterial()
        crystalAccentMat.lightingModel = .constant
        crystalAccentMat.diffuse.contents = UIColor(red: 0.20, green: 0.90, blue: 0.88, alpha: 0.90)

        for side in [Float(-1), Float(1)] {
            for alongOff in [Float(-2.1), Float(0.0), Float(2.1)] {
                if !hasBundledRocks {
                    let rockPos = Self.laneToWorld(along: alongOff, across: side * 8.35)
                    let h: Float = alongOff == 0 ? 1.05 : 1.45
                    let rockGeo = SCNCylinder(radius: CGFloat(0.68), height: CGFloat(h))
                    rockGeo.radialSegmentCount = 6
                    rockGeo.materials = [outerBankMat]
                    let rock = SCNNode(geometry: rockGeo)
                    rock.position = SCNVector3(rockPos.x, h * 0.5 - 0.05, rockPos.y)
                    rock.eulerAngles.y = Self.laneYaw + alongOff * 0.3
                    rock.castsShadow = false
                    parent.addChildNode(rock)
                }

                if alongOff == 0 {
                    let shardGeo = SCNCone(topRadius: 0.0, bottomRadius: 0.18, height: 0.65)
                    shardGeo.radialSegmentCount = 5
                    shardGeo.materials = [crystalAccentMat]
                    let shard = SCNNode(geometry: shardGeo)
                    let cPos = Self.laneToWorld(along: 0, across: side * 7.82)
                    shard.position = SCNVector3(cPos.x, 0.30, cPos.y)
                    shard.eulerAngles = SCNVector3(0.15 * side, Self.laneYaw, -0.18 * side)
                    shard.castsShadow = false
                    parent.addChildNode(shard)
                }
            }
        }
    }

    // MARK: - 3. 1:1 Meter Paved Mid-Lane Stone Road (Width 8.6m, Top at y = 0.0m)

    private func buildPavedMidLaneRoad(in parent: SCNNode, oledPureDark: Bool) {
        let roadWidth = CGFloat(Self.laneWidth) // 8.60m chuẩn
        let roadLength: CGFloat = 35.0          // Phủ trọn 25m giữa 2 trụ + 5m thềm sau mỗi trụ

        // Chia mặt đường làm 2 nhịp lớn Nam-Tây & Bắc-Đông nối với nhau qua Thềm Đá Lội Sông ở giữa
        // để nước sông Ngọc Bích len nhẹ qua hai bên mép đường trung tâm mà mặt sàn vẫn phẳng y = 0.0m!
        let topMat = SCNMaterial()
        topMat.lightingModel = .blinn
        topMat.diffuse.contents = midLaneRoadTexture(oledPureDark: oledPureDark)
        topMat.specular.contents = UIColor(red: 0.30, green: 0.36, blue: 0.46, alpha: 1.0)
        topMat.shininess = 0.22
        topMat.writesToDepthBuffer = true

        let sideMat = SCNMaterial()
        sideMat.lightingModel = .lambert
        sideMat.diffuse.contents = UIColor(red: 0.10, green: 0.14, blue: 0.21, alpha: 1.0)

        let roadBox = SCNBox(width: roadWidth, height: 0.26, length: roadLength, chamferRadius: 0.04)
        roadBox.materials = [sideMat, sideMat, sideMat, sideMat, topMat, sideMat]

        let roadNode = SCNNode(geometry: roadBox)
        roadNode.name = "moba_midlane_road_slab"
        // Đặt tâm hộp dày 0.26m ở y = -0.13m để mặt trên nằm chính xác tuyệt đối tại y = 0.000m!
        roadNode.position = SCNVector3(0, -0.13, 0)
        roadNode.eulerAngles.y = Self.laneYaw
        roadNode.castsShadow = false
        parent.addChildNode(roadNode)

        // Dải ngọc lục bảo khảm chìm ngang điểm giao cắt Sông - Đường Giữa (`along = ±2.95m`)
        let fordTrimMat = SCNMaterial()
        fordTrimMat.lightingModel = .constant
        fordTrimMat.diffuse.contents = UIColor(red: 0.18, green: 0.84, blue: 0.90, alpha: 0.52)

        for sign in [Float(-1), Float(1)] {
            let trimGeo = SCNBox(width: CGFloat(Self.laneWidth - 0.35), height: 0.006, length: 0.10, chamferRadius: 0.002)
            trimGeo.materials = [fordTrimMat]
            let trimNode = SCNNode(geometry: trimGeo)
            let p = Self.laneToWorld(along: sign * 2.96, across: 0)
            trimNode.position = SCNVector3(p.x, 0.002, p.y)
            trimNode.eulerAngles.y = Self.laneYaw
            trimNode.castsShadow = false
            parent.addChildNode(trimNode)
        }
    }

    // MARK: - 4. Sculpted 3D Side Stone Walls (`across = ±4.3m`, `abs(along) > 3.0m`)

    private func buildSculptedSideStoneWalls(in parent: SCNNode, oledPureDark: Bool) {
        let wallGroup = SCNNode()
        wallGroup.name = "moba_side_stone_walls"
        parent.addChildNode(wallGroup)

        let curbStoneMat = SCNMaterial()
        curbStoneMat.lightingModel = .blinn
        curbStoneMat.diffuse.contents = oledPureDark
            ? UIColor(red: 0.15, green: 0.20, blue: 0.29, alpha: 1.0)
            : UIColor(red: 0.20, green: 0.26, blue: 0.36, alpha: 1.0)
        curbStoneMat.specular.contents = UIColor(white: 0.35, alpha: 1.0)

        let cliffRockMat = SCNMaterial()
        cliffRockMat.lightingModel = .lambert
        cliffRockMat.diffuse.contents = oledPureDark
            ? UIColor(red: 0.11, green: 0.15, blue: 0.23, alpha: 1.0)
            : UIColor(red: 0.15, green: 0.20, blue: 0.30, alpha: 1.0)

        let mossCapMat = SCNMaterial()
        mossCapMat.lightingModel = .lambert
        mossCapMat.diffuse.contents = UIColor(red: 0.11, green: 0.34, blue: 0.28, alpha: 1.0)

        let goldTrimMat = SCNMaterial()
        goldTrimMat.lightingModel = .blinn
        goldTrimMat.diffuse.contents = UIColor(red: 0.86, green: 0.72, blue: 0.34, alpha: 1.0)
        goldTrimMat.specular.contents = UIColor.white

        let blueRuneMat = SCNMaterial()
        blueRuneMat.lightingModel = .constant
        blueRuneMat.diffuse.contents = UIColor(red: 0.20, green: 0.82, blue: 1.00, alpha: 0.92)

        let redRuneMat = SCNMaterial()
        redRuneMat.lightingModel = .constant
        redRuneMat.diffuse.contents = UIColor(red: 1.00, green: 0.28, blue: 0.36, alpha: 0.92)

        // Ưu tiên dựng 8 đoạn tường đá từ model 3D thật `prop_wall.glb` khớp khít từng đoạn `MOBAMapConfig.stoneWallSegments`
        if let probeWall = LocalModelLoader.shared.loadMapPropNode(stem: "prop_wall"),
           let wallBounds = LocalModelLoader.computeExactHierarchyBounds(of: probeWall) {
            let rawW = max(1e-4, wallBounds.max.x - wallBounds.min.x)
            let rawH = max(1e-4, wallBounds.max.y - wallBounds.min.y)
            let rawD = max(1e-4, wallBounds.max.z - wallBounds.min.z)
            let longAxisIsX = (rawW >= rawD)
            let rawLongSpan = longAxisIsX ? rawW : rawD
            let rawDepthSpan = longAxisIsX ? rawD : rawW

            let targetWallHeight: Float = 1.12
            let targetWallDepth: Float = 0.68
            let preferredTileLength: Float = 3.45

            for seg in MOBAMapConfig.stoneWallSegments {
                var startXZ = seg.startXZ
                var endXZ = seg.endXZ
                // Kéo dài thêm 5.4m phía sau 2 trụ đối với 4 đoạn tường dọc đường giữa để khung cảnh khép kín đẹp mắt
                if seg.id.hasSuffix("_lane") {
                    let (sa, sc) = Self.worldToLane(startXZ)
                    let (ea, ec) = Self.worldToLane(endXZ)
                    if abs(sa) > abs(ea) {
                        startXZ = Self.laneToWorld(along: (sa >= 0 ? 16.6 : -16.6), across: sc)
                    } else {
                        endXZ = Self.laneToWorld(along: (ea >= 0 ? 16.6 : -16.6), across: ec)
                    }
                }

                let delta = endXZ - startXZ
                let segLength = simd_length(delta)
                guard segLength > 0.2 else { continue }
                let dir = delta / segLength
                let tileCount = max(1, Int(round(segLength / preferredTileLength)))
                let tileLength = segLength / Float(tileCount)
                let yaw = longAxisIsX ? atan2(-dir.y, dir.x) : atan2(dir.x, dir.y)

                let scaleLong = (tileLength * 1.03) / rawLongSpan
                let scaleH = targetWallHeight / rawH
                let scaleDepth = targetWallDepth / rawDepthSpan
                let scaleVec = longAxisIsX
                    ? SIMD3<Float>(scaleLong, scaleH, scaleDepth)
                    : SIMD3<Float>(scaleDepth, scaleH, scaleLong)

                for t in 0..<tileCount {
                    guard let wallClone = LocalModelLoader.shared.loadMapPropNode(stem: "prop_wall") else { continue }
                    let frac = (Float(t) + 0.5) / Float(tileCount)
                    let centerOnLine = startXZ + delta * frac
                    // Lùi ra ngoài đúng nửa bề dày tường theo `-seg.normalXZ` để mặt trong khớp 100% đường va chạm!
                    let centerOutward = centerOnLine - seg.normalXZ * (targetWallDepth * 0.5)

                    let holder = Self.wrapNormalizedProp(
                        wallClone,
                        precomputedBounds: wallBounds,
                        scale: scaleVec,
                        bottomY: -0.02
                    )
                    holder.position = SCNVector3(centerOutward.x, 0, centerOutward.y)
                    holder.eulerAngles.y = yaw
                    wallGroup.addChildNode(holder)
                }
            }

            // Giữ 4 trụ đá Cổ Ngữ đầu cửa sông + dải sáng phân định đội Xanh/Đỏ để người chơi dễ đọc khe sông 6.0m
            let laneRuneLen: Float = 13.4
            let laneRuneCenterAlong: Float = Self.halfRiverOpening + laneRuneLen * 0.5
            let runeStripGeo = SCNBox(width: 0.07, height: 0.04, length: CGFloat(laneRuneLen), chamferRadius: 0.015)

            for alongSign in [Float(-1), Float(1)] {
                let teamRuneMat = (alongSign < 0) ? blueRuneMat : redRuneMat
                for acrossSign in [Float(-1), Float(1)] {
                    let stripCopy = runeStripGeo.copy() as! SCNBox
                    stripCopy.materials = [teamRuneMat]
                    let stripWorld = Self.laneToWorld(
                        along: alongSign * laneRuneCenterAlong,
                        across: acrossSign * (Self.halfLaneWidth + 0.08)
                    )
                    let stripNode = SCNNode(geometry: stripCopy)
                    stripNode.position = SCNVector3(stripWorld.x, 0.04, stripWorld.y)
                    stripNode.eulerAngles.y = Self.laneYaw
                    stripNode.castsShadow = false
                    wallGroup.addChildNode(stripNode)

                    let gateWorld = Self.laneToWorld(along: alongSign * 3.16, across: acrossSign * 4.66)
                    let gatePillar = buildRiverGateObelisk(
                        stoneMat: curbStoneMat,
                        goldMat: goldTrimMat,
                        runeMat: teamRuneMat
                    )
                    gatePillar.position = SCNVector3(gateWorld.x, 0, gateWorld.y)
                    gatePillar.eulerAngles.y = Self.laneYaw
                    wallGroup.addChildNode(gatePillar)
                }
            }
            return
        }

        // Dự phòng procedural nếu thiếu `prop_wall.glb`
        // Mỗi đoạn tường kéo dài từ `abs(along) = 3.00m` đến `17.20m` (chiều dài 14.20m, tâm tại ±10.10m).
        // Mặt trong của tường nằm đúng tại `abs(across) = 4.30m` để khớp 100% bán kính trượt tường của GameplayScale!
        let segmentLength: Float = 14.20
        let segmentCenterAlong: Float = Self.halfRiverOpening + segmentLength * 0.5 // 3.0 + 7.1 = 10.10m
        let curbThickness: Float = 0.84
        let curbHeight: Float = 0.56

        let curbGeo = SCNBox(
            width: CGFloat(curbThickness),
            height: CGFloat(curbHeight),
            length: CGFloat(segmentLength),
            chamferRadius: 0.08
        )
        curbGeo.materials = [curbStoneMat]

        let runeStripGeo = SCNBox(width: 0.08, height: 0.05, length: CGFloat(segmentLength - 0.4), chamferRadius: 0.02)

        for alongSign in [Float(-1), Float(1)] {
            let isBlueSide = alongSign < 0
            let teamRuneMat = isBlueSide ? blueRuneMat : redRuneMat

            for acrossSign in [Float(-1), Float(1)] {
                // 1. Bờ kè đá chạm khắc sát mép đường (`abs(across)` từ `4.30m` -> `5.14m`)
                let curbAcross = acrossSign * (Self.halfLaneWidth + curbThickness * 0.5)
                let curbWorld = Self.laneToWorld(along: alongSign * segmentCenterAlong, across: curbAcross)
                let curbNode = SCNNode(geometry: curbGeo)
                curbNode.position = SCNVector3(curbWorld.x, curbHeight * 0.5, curbWorld.y)
                curbNode.eulerAngles.y = Self.laneYaw
                wallGroup.addChildNode(curbNode)

                // 2. Dải ngọc năng lượng xanh / đỏ chạy dọc đỉnh kè đá
                let stripGeoCopy = runeStripGeo.copy() as! SCNBox
                stripGeoCopy.materials = [teamRuneMat]
                let stripAcross = acrossSign * (Self.halfLaneWidth + 0.16)
                let stripWorld = Self.laneToWorld(along: alongSign * segmentCenterAlong, across: stripAcross)
                let stripNode = SCNNode(geometry: stripGeoCopy)
                stripNode.position = SCNVector3(stripWorld.x, curbHeight + 0.02, stripWorld.y)
                stripNode.eulerAngles.y = Self.laneYaw
                stripNode.castsShadow = false
                wallGroup.addChildNode(stripNode)

                // 3. Khối vách đá điêu khắc đa giác nhấp nhô phía sau bờ kè (`abs(across)` từ `4.85m` -> `6.65m`)
                let rockOffsets: [(along: Float, height: Float, radius: Float)] = [
                    (4.45, 1.28, 0.92),
                    (6.35, 1.72, 1.10),
                    (8.55, 1.46, 0.98),
                    (10.85, 1.85, 1.15),
                    (13.35, 1.52, 1.02),
                    (15.75, 1.92, 1.18)
                ]
                for (aOff, rHeight, rRad) in rockOffsets {
                    let rockAcross = acrossSign * (Self.halfLaneWidth + 0.58 + rRad * 0.75)
                    let rockWorld = Self.laneToWorld(along: alongSign * aOff, across: rockAcross)

                    let monolith = SCNCylinder(radius: CGFloat(rRad), height: CGFloat(rHeight))
                    monolith.radialSegmentCount = 6
                    monolith.materials = [cliffRockMat]
                    let mNode = SCNNode(geometry: monolith)
                    mNode.position = SCNVector3(rockWorld.x, rHeight * 0.5, rockWorld.y)
                    mNode.eulerAngles.y = Self.laneYaw + (aOff * 0.45)
                    wallGroup.addChildNode(mNode)

                    // Mảng rêu xanh phủ đỉnh vách đá kiểu Liên Quân
                    let cap = SCNCylinder(radius: CGFloat(rRad * 0.82), height: 0.12)
                    cap.radialSegmentCount = 6
                    cap.materials = [mossCapMat]
                    let capNode = SCNNode(geometry: cap)
                    capNode.position = SCNVector3(rockWorld.x, rHeight + 0.03, rockWorld.y)
                    capNode.eulerAngles.y = mNode.eulerAngles.y
                    capNode.castsShadow = false
                    wallGroup.addChildNode(capNode)
                }

                // 4. Trụ đá Cổ Ngữ đầu cửa sông (`abs(along) = 3.42m, abs(across) = 4.92m`)
                let gateWorld = Self.laneToWorld(along: alongSign * 3.42, across: acrossSign * 4.92)
                let gatePillar = buildRiverGateObelisk(
                    stoneMat: curbStoneMat,
                    goldMat: goldTrimMat,
                    runeMat: teamRuneMat
                )
                gatePillar.position = SCNVector3(gateWorld.x, 0, gateWorld.y)
                gatePillar.eulerAngles.y = Self.laneYaw
                wallGroup.addChildNode(gatePillar)
            }
        }
    }

    private func buildRiverGateObelisk(
        stoneMat: SCNMaterial,
        goldMat: SCNMaterial,
        runeMat: SCNMaterial
    ) -> SCNNode {
        let holder = SCNNode()

        let base = SCNBox(width: 0.92, height: 1.18, length: 0.82, chamferRadius: 0.08)
        base.materials = [stoneMat]
        let baseNode = SCNNode(geometry: base)
        baseNode.position = SCNVector3(0, 0.59, 0)
        holder.addChildNode(baseNode)

        let collar = SCNBox(width: 1.00, height: 0.12, length: 0.90, chamferRadius: 0.03)
        collar.materials = [goldMat]
        let collarNode = SCNNode(geometry: collar)
        collarNode.position = SCNVector3(0, 1.16, 0)
        holder.addChildNode(collarNode)

        let gem = SCNCone(topRadius: 0.0, bottomRadius: 0.20, height: 0.44)
        gem.radialSegmentCount = 4
        gem.materials = [runeMat]
        let gemNode = SCNNode(geometry: gem)
        gemNode.position = SCNVector3(0, 1.48, 0)
        gemNode.castsShadow = false
        holder.addChildNode(gemNode)

        return holder
    }

    // MARK: - 5. Blue (SW) & Red (NE) 3D MOBA Tier-1 Crystal Towers (~4.1m tall, ±12.5m)

    private func buildMidLaneTier1Towers(in parent: SCNNode) {
        let bluePos = MOBAMapConfig.blueTowerPositionXZ // (-8.8388, +8.8388)
        let blueTower = buildTier1CrystalTurret(isBlueTeam: true)
        blueTower.name = "moba_tower_blue_t1"
        blueTower.position = SCNVector3(bluePos.x, 0, bluePos.y)
        blueTower.eulerAngles.y = Self.laneYaw // Hướng thẳng về tâm (0, 0) dọc +laneAxis
        parent.addChildNode(blueTower)

        let redPos = MOBAMapConfig.redTowerPositionXZ // (+8.8388, -8.8388)
        let redTower = buildTier1CrystalTurret(isBlueTeam: false)
        redTower.name = "moba_tower_red_t1"
        redTower.position = SCNVector3(redPos.x, 0, redPos.y)
        redTower.eulerAngles.y = Self.laneYaw + .pi // Hướng ngược về tâm (0, 0) dọc -laneAxis
        parent.addChildNode(redTower)
    }

    private func buildTier1CrystalTurret(isBlueTeam: Bool) -> SCNNode {
        let root = SCNNode()

        let teamColor = isBlueTeam
            ? UIColor(red: 0.16, green: 0.84, blue: 1.00, alpha: 1.0)
            : UIColor(red: 1.00, green: 0.24, blue: 0.32, alpha: 1.0)

        let goldMat = SCNMaterial()
        goldMat.lightingModel = .blinn
        goldMat.diffuse.contents = UIColor(red: 0.92, green: 0.76, blue: 0.34, alpha: 1.0)
        goldMat.specular.contents = UIColor.white
        goldMat.shininess = 0.65

        let crystalMat = SCNMaterial()
        crystalMat.lightingModel = .blinn
        crystalMat.diffuse.contents = teamColor
        crystalMat.emission.contents = teamColor.withAlphaComponent(0.78)
        crystalMat.specular.contents = UIColor.white

        // 0. Vòng tròn cổ ngữ chân trụ & cung ranh giới tầm trụ dưới mặt đất (y = 0.008m)
        let rangePlane = SCNPlane(width: 5.4, height: 5.4)
        let rangeMat = SCNMaterial()
        rangeMat.lightingModel = .constant
        rangeMat.diffuse.contents = towerBaseDecalTexture()
        rangeMat.multiply.contents = teamColor.withAlphaComponent(0.55)
        rangeMat.writesToDepthBuffer = false
        rangeMat.blendMode = .add
        rangePlane.materials = [rangeMat]
        let rangeNode = SCNNode(geometry: rangePlane)
        rangeNode.eulerAngles.x = -.pi * 0.5
        rangeNode.position = SCNVector3(0, 0.008, 0)
        rangeNode.castsShadow = false
        root.addChildNode(rangeNode)

        var haloHeight: Float = 2.88
        var crystalCenterHeight: Float = 3.22

        // 1. Ưu tiên thân tháp 3D CC0 `prop_tower.glb` (~3.55m thân đá + pha lê lơ lửng đạt đỉnh ~4.15m) + 2 lá cờ đội hai bên
        if let towerProp = LocalModelLoader.shared.loadMapPropNode(stem: "prop_tower"),
           let bounds = LocalModelLoader.computeExactHierarchyBounds(of: towerProp) {
            let rawH = max(1e-4, bounds.max.y - bounds.min.y)
            let desiredStoneHeight: Float = 3.42
            let uniformScale = desiredStoneHeight / rawH

            // Tách vật liệu & tô màu mái tháp (`Main`) theo đội Xanh / Đỏ để phân biệt 2 đầu đường giữa rõ rệt
            let teamRoofTint = isBlueTeam
                ? UIColor(red: 0.10, green: 0.48, blue: 0.94, alpha: 1.0)
                : UIColor(red: 0.84, green: 0.16, blue: 0.22, alpha: 1.0)
            Self.tintClonedPropMaterials(in: towerProp) { mat in
                let lower = (mat.name ?? "").lowercased()
                if lower == "main" {
                    mat.diffuse.contents = teamRoofTint
                    mat.emission.contents = teamRoofTint.withAlphaComponent(0.16)
                }
            }

            let wrappedTower = Self.wrapNormalizedProp(
                towerProp,
                precomputedBounds: bounds,
                scale: SIMD3<Float>(repeating: uniformScale),
                bottomY: 0.0
            )
            wrappedTower.name = "moba_prop_tower_mesh"
            root.addChildNode(wrappedTower)

            haloHeight = 3.58
            crystalCenterHeight = 3.92

            // Gắn 2 cờ hiệu đội (`prop_banner_blue.glb` / `prop_banner_red.glb`) gọn hai bên sườn sau trụ
            let bannerStem = isBlueTeam ? "prop_banner_blue" : "prop_banner_red"
            if let probeBanner = LocalModelLoader.shared.loadMapPropNode(stem: bannerStem),
               let bannerBounds = LocalModelLoader.computeExactHierarchyBounds(of: probeBanner) {
                let bRawH = max(1e-4, bannerBounds.max.y - bannerBounds.min.y)
                let bScale = 2.05 / bRawH

                for side in [Float(-1), Float(1)] {
                    guard let bannerNode = (side < 0 ? probeBanner : LocalModelLoader.shared.loadMapPropNode(stem: bannerStem)) else {
                        continue
                    }
                    let wrappedBanner = Self.wrapNormalizedProp(
                        bannerNode,
                        precomputedBounds: bannerBounds,
                        scale: SIMD3<Float>(repeating: bScale),
                        bottomY: 0.0
                    )
                    wrappedBanner.position = SCNVector3(side * 1.24, 0.0, -0.34)
                    wrappedBanner.eulerAngles.y = side * 0.24
                    Self.setCastsShadowRecursive(wrappedBanner, castsShadow: false)
                    root.addChildNode(wrappedBanner)
                }
            }
        } else {
            // Dự phòng procedural nếu thiếu `prop_tower.glb`
            let stoneMat = SCNMaterial()
            stoneMat.lightingModel = .blinn
            stoneMat.diffuse.contents = isBlueTeam
                ? UIColor(red: 0.16, green: 0.22, blue: 0.34, alpha: 1.0)
                : UIColor(red: 0.26, green: 0.17, blue: 0.22, alpha: 1.0)
            stoneMat.specular.contents = UIColor(white: 0.45, alpha: 1.0)

            let obsidianMat = SCNMaterial()
            obsidianMat.lightingModel = .blinn
            obsidianMat.diffuse.contents = UIColor(red: 0.08, green: 0.10, blue: 0.16, alpha: 1.0)
            obsidianMat.specular.contents = UIColor(white: 0.6, alpha: 1.0)

            // Bệ đá bát giác 2 tầng khớp chính xác bán kính va chạm `1.15m`
            let lowerPedestal = SCNCylinder(radius: CGFloat(Self.towerCollisionRadius), height: 0.46)
            lowerPedestal.radialSegmentCount = 8
            lowerPedestal.materials = [stoneMat]
            let lowerNode = SCNNode(geometry: lowerPedestal)
            lowerNode.position = SCNVector3(0, 0.23, 0)
            root.addChildNode(lowerNode)

            let goldRim = SCNCylinder(radius: 1.02, height: 0.14)
            goldRim.radialSegmentCount = 8
            goldRim.materials = [goldMat]
            let rimNode = SCNNode(geometry: goldRim)
            rimNode.position = SCNVector3(0, 0.52, 0)
            root.addChildNode(rimNode)

            // Thân trụ thuôn cao kiểu kiến trúc tháp canh Liên Quân (0.58m -> 2.55m)
            let coreShaft = SCNCone(topRadius: 0.36, bottomRadius: 0.66, height: 1.98)
            coreShaft.radialSegmentCount = 8
            coreShaft.materials = [obsidianMat]
            let shaftNode = SCNNode(geometry: coreShaft)
            shaftNode.position = SCNVector3(0, 1.56, 0)
            root.addChildNode(shaftNode)

            let finGeo = SCNBox(width: 0.20, height: 1.85, length: 0.42, chamferRadius: 0.04)
            finGeo.materials = [stoneMat]
            let finTrimGeo = SCNBox(width: 0.22, height: 0.38, length: 0.46, chamferRadius: 0.03)
            finTrimGeo.materials = [goldMat]

            for i in 0..<4 {
                let angle = Float(i) * (.pi * 0.5) + (.pi * 0.25)
                let finPivot = SCNNode()
                finPivot.eulerAngles.y = angle

                let fin = SCNNode(geometry: finGeo)
                fin.position = SCNVector3(0, 1.48, 0.58)
                fin.eulerAngles.x = -0.13
                finPivot.addChildNode(fin)

                let trim = SCNNode(geometry: finTrimGeo)
                trim.position = SCNVector3(0, 2.26, 0.48)
                trim.eulerAngles.x = -0.13
                finPivot.addChildNode(trim)

                root.addChildNode(finPivot)
            }

            let crestGeo = SCNBox(width: 0.46, height: 0.68, length: 0.14, chamferRadius: 0.04)
            crestGeo.materials = [goldMat]
            let crestNode = SCNNode(geometry: crestGeo)
            crestNode.position = SCNVector3(0, 1.65, 0.56)
            root.addChildNode(crestNode)

            let crestGemGeo = SCNSphere(radius: 0.13)
            crestGemGeo.segmentCount = 10
            crestGemGeo.materials = [crystalMat]
            let crestGem = SCNNode(geometry: crestGemGeo)
            crestGem.position = SCNVector3(0, 1.68, 0.64)
            root.addChildNode(crestGem)
        }

        // 3. Vòng kim cô hoàng kim lơ lửng trên đỉnh trụ
        let haloGeo = SCNTorus(ringRadius: 0.62, pipeRadius: 0.055)
        haloGeo.ringSegmentCount = 18
        haloGeo.pipeSegmentCount = 8
        haloGeo.materials = [goldMat]
        let haloNode = SCNNode(geometry: haloGeo)
        haloNode.position = SCNVector3(0, haloHeight, 0)
        haloNode.eulerAngles.x = 0.20
        haloNode.castsShadow = false
        haloNode.runAction(.repeatForever(.rotateBy(x: 0, y: CGFloat.pi * 2.0, z: 0, duration: 9.0)))
        root.addChildNode(haloNode)

        // 4. Viên đại pha lê năng lượng lơ lửng trên đỉnh trụ (tổng chiều cao ~4.1m–4.3m nổi bật hai đầu sân!)
        let crystalHolder = SCNNode()
        crystalHolder.position = SCNVector3(0, crystalCenterHeight, 0)

        let upperCrystal = SCNCone(topRadius: 0.0, bottomRadius: 0.32, height: 0.58)
        upperCrystal.radialSegmentCount = 6
        upperCrystal.materials = [crystalMat]
        let upperCrystalNode = SCNNode(geometry: upperCrystal)
        upperCrystalNode.position = SCNVector3(0, 0.27, 0)
        upperCrystalNode.castsShadow = false
        crystalHolder.addChildNode(upperCrystalNode)

        let lowerCrystal = SCNCone(topRadius: 0.32, bottomRadius: 0.0, height: 0.40)
        lowerCrystal.radialSegmentCount = 6
        lowerCrystal.materials = [crystalMat]
        let lowerCrystalNode = SCNNode(geometry: lowerCrystal)
        lowerCrystalNode.position = SCNVector3(0, -0.22, 0)
        lowerCrystalNode.castsShadow = false
        crystalHolder.addChildNode(lowerCrystalNode)

        let bobUp = SCNAction.moveBy(x: 0, y: 0.11, z: 0, duration: 1.55)
        bobUp.timingMode = .easeInEaseOut
        let bobDown = SCNAction.moveBy(x: 0, y: -0.11, z: 0, duration: 1.55)
        bobDown.timingMode = .easeInEaseOut
        crystalHolder.runAction(.repeatForever(.sequence([bobUp, bobDown])))
        crystalHolder.runAction(.repeatForever(.rotateBy(x: 0, y: -CGFloat.pi * 2.0, z: 0, duration: 6.5)))

        root.addChildNode(crystalHolder)
        return root
    }

    // MARK: - 6. Four Deep-Green River Grass Brushes (`along: ±2.2m, across: ±4.8m`, radius `1.25m`)

    private func buildFourRiverGrassBrushes(in parent: SCNNode) {
        let brushRoot = SCNNode()
        brushRoot.name = "moba_river_grass_brushes"
        parent.addChildNode(brushRoot)

        let deepLeafMat = SCNMaterial()
        deepLeafMat.lightingModel = .lambert
        deepLeafMat.diffuse.contents = UIColor(red: 0.06, green: 0.36, blue: 0.22, alpha: 1.0)

        let lushTipMat = SCNMaterial()
        lushTipMat.lightingModel = .blinn
        lushTipMat.diffuse.contents = UIColor(red: 0.16, green: 0.64, blue: 0.34, alpha: 1.0)
        lushTipMat.specular.contents = UIColor(red: 0.45, green: 0.85, blue: 0.55, alpha: 1.0)
        lushTipMat.emission.contents = UIColor(red: 0.04, green: 0.14, blue: 0.08, alpha: 1.0)

        let fireflyMat = SCNMaterial()
        fireflyMat.lightingModel = .constant
        fireflyMat.diffuse.contents = UIColor(red: 0.48, green: 1.00, blue: 0.76, alpha: 0.88)

        let padMat = SCNMaterial()
        padMat.lightingModel = .constant
        padMat.diffuse.contents = brushGroundPadTexture()
        padMat.writesToDepthBuffer = false
        padMat.blendMode = .alpha

        let probeBush = LocalModelLoader.shared.loadMapPropNode(stem: "prop_bush")
        let bushBounds = probeBush.flatMap { LocalModelLoader.computeExactHierarchyBounds(of: $0) }
        var usedProbeBush = false

        for (index, brushZone) in MOBAMapConfig.brushZones.enumerated() {
            let worldPos = brushZone.centerXZ
            let clusterHolder = SCNNode()
            clusterHolder.name = "moba_river_brush_\(index)"
            clusterHolder.position = SCNVector3(worldPos.x, 0, worldPos.y)
            brushRoot.addChildNode(clusterHolder)

            // 1. Thảm rêu xanh thẫm bán kính đúng 1.25m (đường kính 2.50m) báo vùng ẩn thân bụi cỏ
            let padPlane = SCNPlane(width: CGFloat(brushZone.radius * 2.0), height: CGFloat(brushZone.radius * 2.0))
            padPlane.materials = [padMat]
            let padNode = SCNNode(geometry: padPlane)
            padNode.eulerAngles.x = -.pi * 0.5
            padNode.position = SCNVector3(0, 0.008, 0)
            padNode.castsShadow = false
            clusterHolder.addChildNode(padNode)

            // 2. Cụm bụi cỏ 3D (ưu tiên model CC0 `prop_bush.glb` nhuộm xanh ngọc MOBA, dự phòng khóm cỏ procedural)
            let swayPivot = SCNNode()
            clusterHolder.addChildNode(swayPivot)

            if let bBounds = bushBounds {
                let rawH = max(1e-4, bBounds.max.y - bBounds.min.y)
                let subSpecs: [(dx: Float, dz: Float, height: Float, yaw: Float)] = [
                    (0.00,  0.00, 1.12, Float(index) * 0.9),
                    (0.46,  0.24, 0.84, Float(index) * 1.1 + 1.8),
                    (-0.44, -0.22, 0.80, Float(index) * 1.3 + 3.6)
                ]
                let vibrantEmerald = UIColor(red: 0.11, green: 0.58, blue: 0.30, alpha: 1.0)
                let softEmeraldEmit = UIColor(red: 0.02, green: 0.11, blue: 0.05, alpha: 1.0)

                for spec in subSpecs {
                    let bushModel: SCNNode?
                    if !usedProbeBush, let first = probeBush {
                        usedProbeBush = true
                        bushModel = first
                    } else {
                        bushModel = LocalModelLoader.shared.loadMapPropNode(stem: "prop_bush")
                    }
                    guard let model = bushModel else { continue }

                    Self.tintClonedPropMaterials(in: model) { mat in
                        mat.diffuse.contents = vibrantEmerald
                        mat.emission.contents = softEmeraldEmit
                        mat.roughness.contents = CGFloat(0.76)
                    }

                    let scale = spec.height / rawH
                    let wrapped = Self.wrapNormalizedProp(
                        model,
                        precomputedBounds: bBounds,
                        scale: SIMD3<Float>(repeating: scale),
                        bottomY: -0.02
                    )
                    wrapped.position = SCNVector3(spec.dx, 0, spec.dz)
                    wrapped.eulerAngles.y = spec.yaw
                    Self.setCastsShadowRecursive(wrapped, castsShadow: false)
                    swayPivot.addChildNode(wrapped)
                }
            } else {
                // Dự phòng procedural nếu thiếu `prop_bush.glb`
                for i in 0..<6 {
                    let a = Float(i) * (.pi / 3.0) + Float(index) * 0.4
                    let r: Float = 0.34
                    let blade = makeGrassTuftBlade(
                        height: 1.24 + Float(i % 2) * 0.14,
                        baseRadius: 0.20,
                        material: i % 2 == 0 ? lushTipMat : deepLeafMat
                    )
                    blade.position = SCNVector3(cos(a) * r, 0, sin(a) * r)
                    blade.eulerAngles = SCNVector3(sin(a) * 0.22, a, -cos(a) * 0.22)
                    Self.setCastsShadowRecursive(blade, castsShadow: false)
                    swayPivot.addChildNode(blade)
                }

                for i in 0..<11 {
                    let a = Float(i) * (2.0 * .pi / 11.0) + 0.2
                    let r: Float = 0.78 + Float(i % 3) * 0.11
                    let blade = makeGrassTuftBlade(
                        height: 0.92 + Float(i % 3) * 0.12,
                        baseRadius: 0.19,
                        material: i % 3 == 0 ? lushTipMat : deepLeafMat
                    )
                    blade.position = SCNVector3(cos(a) * r, 0, sin(a) * r)
                    blade.eulerAngles = SCNVector3(sin(a) * 0.34, a + 0.5, -cos(a) * 0.34)
                    Self.setCastsShadowRecursive(blade, castsShadow: false)
                    swayPivot.addChildNode(blade)
                }
            }

            // Hai đốm đom đóm sông lơ lửng trên ngọn cỏ
            let sporeGeo = SCNSphere(radius: 0.045)
            sporeGeo.segmentCount = 6
            sporeGeo.materials = [fireflyMat]
            for s in [Float(-1), Float(1)] {
                let spore = SCNNode(geometry: sporeGeo)
                spore.position = SCNVector3(s * 0.38, 1.12 + (s > 0 ? 0.14 : 0), s * -0.26)
                spore.castsShadow = false
                swayPivot.addChildNode(spore)
            }

            brushClusterNodes.append((centerXZ: worldPos, node: swayPivot, isRustling: false))
        }
    }

    // MARK: - 7. Outer Jungle Forest & Riverbank Cliffs (`prop_pine_group.glb` & `prop_rock_group.glb`)

    /// Đặt rừng thông 3D và khối đá bờ sông quanh chu vi ngoài khu vực chiến đấu (hoàn toàn ngoài vùng walkable,
    /// `castsShadow = false` tuyệt đối để giữ máy iPhone luôn mát và ít draw call).
    private func buildOuterJungleForestAndCliffs(in parent: SCNNode) {
        let perimeterRoot = SCNNode()
        perimeterRoot.name = "moba_outer_jungle_perimeter"
        parent.addChildNode(perimeterRoot)

        // A. Cụm rừng thông 3D quanh 4 góc rừng & hậu cứ 2 trụ (14 bản sao gọn nhẹ)
        if let probePine = LocalModelLoader.shared.loadMapPropNode(stem: "prop_pine_group"),
           let pineBounds = LocalModelLoader.computeExactHierarchyBounds(of: probePine) {
            let rawH = max(1e-4, pineBounds.max.y - pineBounds.min.y)
            let pinePlacements: [(along: Float, across: Float, height: Float, yaw: Float)] = [
                // Góc rừng Tây-Bắc (SW-NW)
                (-5.6,  7.4, 3.3, 0.4),
                (-9.4,  7.2, 3.8, 1.9),
                (-13.6, 7.6, 4.1, 3.2),
                // Góc rừng Đông-Nam (SW-SE)
                (-5.6, -7.4, 3.2, 2.5),
                (-9.6, -7.3, 3.9, 0.8),
                (-13.8, -7.5, 4.0, 4.4),
                // Góc rừng Bắc-Tây (NE-NW)
                (5.6,   7.4, 3.4, 5.1),
                (9.5,   7.2, 3.7, 1.2),
                (13.6,  7.6, 4.2, 2.8),
                // Góc rừng Đông-Nam trên (NE-SE)
                (5.6,  -7.4, 3.3, 3.9),
                (9.6,  -7.3, 3.8, 0.3),
                (13.8, -7.5, 4.1, 5.6),
                // Khung rừng xa sau Trụ Xanh & Trụ Đỏ
                (-16.8, -2.8, 3.6, 1.5),
                (16.8,   2.8, 3.6, 4.7)
            ]

            for (idx, p) in pinePlacements.enumerated() {
                guard let pineNode = (idx == 0 ? probePine : LocalModelLoader.shared.loadMapPropNode(stem: "prop_pine_group")) else {
                    continue
                }
                let s = p.height / rawH
                let wrapped = Self.wrapNormalizedProp(
                    pineNode,
                    precomputedBounds: pineBounds,
                    scale: SIMD3<Float>(repeating: s),
                    bottomY: -0.08
                )
                let world = Self.laneToWorld(along: p.along, across: p.across)
                wrapped.position = SCNVector3(world.x, 0, world.y)
                wrapped.eulerAngles.y = p.yaw
                Self.setCastsShadowRecursive(wrapped, castsShadow: false)
                perimeterRoot.addChildNode(wrapped)
            }
        }

        // B. Vách đá bờ sông & tảng đá chân tường ngoài (`prop_rock_group.glb`, 12 bản sao)
        if let probeRock = LocalModelLoader.shared.loadMapPropNode(stem: "prop_rock_group"),
           let rockBounds = LocalModelLoader.computeExactHierarchyBounds(of: probeRock) {
            let rawW = max(1e-4, rockBounds.max.x - rockBounds.min.x)
            let rawH = max(1e-4, rockBounds.max.y - rockBounds.min.y)
            let rawD = max(1e-4, rockBounds.max.z - rockBounds.min.z)

            let rockPlacements: [(along: Float, across: Float, width: Float, height: Float, yaw: Float)] = [
                // Hai đầu chặn tự nhiên ngoài túi sông (`abs(across) > 8.4m`)
                (-2.0,  8.9, 2.6, 1.25, 0.3),
                ( 0.0,  9.3, 3.0, 1.45, 1.7),
                ( 2.0,  8.9, 2.6, 1.20, 3.1),
                (-2.0, -8.9, 2.6, 1.20, 2.2),
                ( 0.0, -9.3, 3.0, 1.45, 4.6),
                ( 2.0, -8.9, 2.6, 1.25, 5.5),
                // Cụm đá rìa ngoài tường đường giữa (ngoài `abs(across) >= 6.0m`)
                (-7.4,  6.2, 2.4, 0.95, 1.1),
                (-11.8, 6.1, 2.7, 1.10, 3.8),
                (-7.4, -6.2, 2.4, 0.95, 2.4),
                ( 7.4,  6.2, 2.5, 1.00, 0.7),
                ( 7.4, -6.2, 2.5, 1.00, 4.2),
                ( 11.8, -6.1, 2.7, 1.10, 5.1)
            ]

            for (idx, r) in rockPlacements.enumerated() {
                guard let rockNode = (idx == 0 ? probeRock : LocalModelLoader.shared.loadMapPropNode(stem: "prop_rock_group")) else {
                    continue
                }
                let sx = r.width / rawW
                let sy = r.height / rawH
                let sz = (r.width * 0.92) / rawD
                let wrapped = Self.wrapNormalizedProp(
                    rockNode,
                    precomputedBounds: rockBounds,
                    scale: SIMD3<Float>(sx, sy, sz),
                    bottomY: -0.08
                )
                let world = Self.laneToWorld(along: r.along, across: r.across)
                wrapped.position = SCNVector3(world.x, 0, world.y)
                wrapped.eulerAngles.y = r.yaw
                Self.setCastsShadowRecursive(wrapped, castsShadow: false)
                perimeterRoot.addChildNode(wrapped)
            }
        }
    }

    // MARK: - 3D Prop Normalization, Tinting & Thermal Shadow Helpers

    private static func wrapNormalizedProp(
        _ propNode: SCNNode,
        precomputedBounds bounds: (min: SIMD3<Float>, max: SIMD3<Float>),
        scale: SIMD3<Float>,
        bottomY: Float
    ) -> SCNNode {
        let cx = (bounds.min.x + bounds.max.x) * 0.5
        let cz = (bounds.min.z + bounds.max.z) * 0.5
        let minY = bounds.min.y

        propNode.simdScale = scale
        propNode.simdPosition = SIMD3<Float>(
            -cx * scale.x,
            bottomY - minY * scale.y,
            -cz * scale.z
        )

        let holder = SCNNode()
        holder.addChildNode(propNode)
        return holder
    }

    private static func setCastsShadowRecursive(_ node: SCNNode, castsShadow: Bool) {
        node.castsShadow = castsShadow
        for child in node.childNodes {
            setCastsShadowRecursive(child, castsShadow: castsShadow)
        }
    }

    private static func tintClonedPropMaterials(in root: SCNNode, transform: (SCNMaterial) -> Void) {
        func visit(_ node: SCNNode) {
            if let geo = node.geometry, let copiedGeo = geo.copy() as? SCNGeometry {
                let uniqueMats: [SCNMaterial] = geo.materials.map { mat in
                    let copy = (mat.copy() as? SCNMaterial) ?? mat
                    transform(copy)
                    return copy
                }
                copiedGeo.materials = uniqueMats
                node.geometry = copiedGeo
            }
            for child in node.childNodes {
                visit(child)
            }
        }
        visit(root)
    }

    private func makeGrassTuftBlade(height: Float, baseRadius: Float, material: SCNMaterial) -> SCNNode {
        let cone = SCNCone(topRadius: 0.015, bottomRadius: CGFloat(baseRadius), height: CGFloat(height))
        cone.radialSegmentCount = 5
        cone.materials = [material]
        let leaf = SCNNode(geometry: cone)
        leaf.scale = SCNVector3(1.28, 1.0, 0.58) // Dẹt thành phiến lá cỏ bản rộng
        leaf.position = SCNVector3(0, height * 0.48, 0)
        let holder = SCNNode()
        holder.addChildNode(leaf)
        return holder
    }

    // MARK: - Procedural Stylized MOBA Textures (Cached Once)

    private func midLaneRoadTexture(oledPureDark: Bool) -> UIImage {
        if oledPureDark, let hit = cachedRoadTextureDark { return hit }
        if !oledPureDark, let hit = cachedRoadTextureLight { return hit }

        // Tỉ lệ UV khớp mặt đường `8.6m x 35.0m` -> `512 x 2048` px sắc nét
        let size = CGSize(width: 512, height: 2048)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let rect = CGRect(origin: .zero, size: size)

            let stoneBase = oledPureDark
                ? UIColor(red: 0.105, green: 0.145, blue: 0.215, alpha: 1.0)
                : UIColor(red: 0.165, green: 0.215, blue: 0.305, alpha: 1.0)
            cg.setFillColor(stoneBase.cgColor)
            cg.fill(rect)

            // Ánh chuyển sắc Xanh (nửa dưới / Tây-Nam) -> Ngọc Sông (giữa) -> Đỏ (nửa trên / Đông-Bắc)
            // Lưu ý: Trên mặt trên SCNBox xoay theo laneYaw, trục +Z (+along, Trụ Đỏ NE) ứng với đáy ảnh (y = 2048),
            // trục -Z (-along, Trụ Xanh SW) ứng với đỉnh ảnh (y = 0).
            let laneGradientColors = [
                UIColor(red: 0.10, green: 0.34, blue: 0.52, alpha: 0.32).cgColor,
                stoneBase.withAlphaComponent(0.05).cgColor,
                UIColor(red: 0.10, green: 0.46, blue: 0.50, alpha: 0.36).cgColor,
                stoneBase.withAlphaComponent(0.05).cgColor,
                UIColor(red: 0.48, green: 0.14, blue: 0.20, alpha: 0.32).cgColor
            ] as CFArray
            if let grad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: laneGradientColors,
                locations: [0.0, 0.36, 0.50, 0.64, 1.0]
            ) {
                cg.drawLinearGradient(
                    grad,
                    start: CGPoint(x: 256, y: 0),
                    end: CGPoint(x: 256, y: size.height),
                    options: []
                )
            }

            // Mạch gạch đá phiến lớn lát so le kiểu đường giữa Liên Quân
            let rowH: CGFloat = 64
            let colW: CGFloat = 85.33
            cg.setStrokeColor(UIColor(red: 0.04, green: 0.06, blue: 0.10, alpha: 0.46).cgColor)
            cg.setLineWidth(2.2)

            var rowIndex = 0
            for y in stride(from: CGFloat(0), through: size.height, by: rowH) {
                cg.move(to: CGPoint(x: 0, y: y))
                cg.addLine(to: CGPoint(x: size.width, y: y))

                let stagger: CGFloat = (rowIndex % 2 == 0) ? 0 : (colW * 0.5)
                var x = stagger
                while x < size.width {
                    cg.move(to: CGPoint(x: x, y: y))
                    cg.addLine(to: CGPoint(x: x, y: min(size.height, y + rowH)))
                    x += colW
                }
                rowIndex += 1
            }
            cg.strokePath()

            // Hai đường chỉ vàng kim chạy dọc sát lề đường đá (`across = ±3.85m`)
            cg.setStrokeColor(UIColor(red: 0.86, green: 0.72, blue: 0.36, alpha: 0.38).cgColor)
            cg.setLineWidth(4.0)
            for marginX in [CGFloat(28), size.width - 28] {
                cg.move(to: CGPoint(x: marginX, y: 0))
                cg.addLine(to: CGPoint(x: marginX, y: size.height))
            }
            cg.strokePath()

            // Thềm đá Lội Sông chính giữa bản đồ `(0, 0)` với ấn Pháp Trận Trung Tâm
            let center = CGPoint(x: 256, y: 1024)
            let riverFordRect = CGRect(x: 16, y: center.y - 172, width: 480, height: 344)
            cg.setFillColor(UIColor(red: 0.08, green: 0.36, blue: 0.44, alpha: 0.28).cgColor)
            cg.fill(riverFordRect)

            for (radius, alpha, lineW) in [
                (CGFloat(158), CGFloat(0.42), CGFloat(3.5)),
                (CGFloat(106), CGFloat(0.34), CGFloat(2.5)),
                (CGFloat(44),  CGFloat(0.48), CGFloat(2.5))
            ] {
                cg.setStrokeColor(UIColor(red: 0.24, green: 0.90, blue: 0.95, alpha: alpha).cgColor)
                cg.setLineWidth(lineW)
                cg.strokeEllipse(in: CGRect(
                    x: center.x - radius,
                    y: center.y - radius,
                    width: radius * 2,
                    height: radius * 2
                ))
            }

            // Ngôi sao la bàn 4 cánh chỉ trục Đường Giữa & trục Đường Sông tại (0, 0)
            let compass = UIBezierPath()
            compass.move(to: CGPoint(x: center.x, y: center.y - 142))
            compass.addLine(to: CGPoint(x: center.x + 22, y: center.y - 22))
            compass.addLine(to: CGPoint(x: center.x + 142, y: center.y))
            compass.addLine(to: CGPoint(x: center.x + 22, y: center.y + 22))
            compass.addLine(to: CGPoint(x: center.x, y: center.y + 142))
            compass.addLine(to: CGPoint(x: center.x - 22, y: center.y + 22))
            compass.addLine(to: CGPoint(x: center.x - 142, y: center.y))
            compass.addLine(to: CGPoint(x: center.x - 22, y: center.y - 22))
            compass.close()
            cg.setStrokeColor(UIColor(red: 0.92, green: 0.78, blue: 0.38, alpha: 0.40).cgColor)
            cg.setLineWidth(2.4)
            cg.addPath(compass.cgPath)
            cg.strokePath()
        }

        if oledPureDark {
            cachedRoadTextureDark = image
        } else {
            cachedRoadTextureLight = image
        }
        return image
    }

    private func riverWaterTexture() -> UIImage {
        if let hit = cachedRiverWaterTexture { return hit }
        let size = CGSize(width: 256, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor(red: 0.06, green: 0.42, blue: 0.54, alpha: 1.0).cgColor)
            cg.fill(CGRect(origin: .zero, size: size))

            // Vân sóng nước caustic sáng ngọc bích liền mạch khi wrap repeat
            for row in 0..<8 {
                let baseY = CGFloat(row) * 32.0 + 16.0
                let wave = UIBezierPath()
                wave.move(to: CGPoint(x: 0, y: baseY))
                wave.addCurve(
                    to: CGPoint(x: 128, y: baseY),
                    controlPoint1: CGPoint(x: 42, y: baseY - 12),
                    controlPoint2: CGPoint(x: 86, y: baseY + 12)
                )
                wave.addCurve(
                    to: CGPoint(x: 256, y: baseY),
                    controlPoint1: CGPoint(x: 170, y: baseY - 12),
                    controlPoint2: CGPoint(x: 214, y: baseY + 12)
                )
                cg.setStrokeColor(UIColor(red: 0.34, green: 0.92, blue: 0.96, alpha: row % 2 == 0 ? 0.34 : 0.18).cgColor)
                cg.setLineWidth(row % 2 == 0 ? 3.2 : 2.0)
                cg.addPath(wave.cgPath)
                cg.strokePath()
            }
        }
        cachedRiverWaterTexture = img
        return img
    }

    private func brushGroundPadTexture() -> UIImage {
        if let hit = cachedBrushPadTexture { return hit }
        let size = CGSize(width: 128, height: 128)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let c = CGPoint(x: 64, y: 64)
            let colors = [
                UIColor(red: 0.04, green: 0.26, blue: 0.16, alpha: 0.78).cgColor,
                UIColor(red: 0.06, green: 0.34, blue: 0.20, alpha: 0.45).cgColor,
                UIColor.clear.cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.72, 1.0]) {
                cg.drawRadialGradient(grad, startCenter: c, startRadius: 4, endCenter: c, endRadius: 62, options: [])
            }
            cg.setStrokeColor(UIColor(red: 0.24, green: 0.86, blue: 0.52, alpha: 0.38).cgColor)
            cg.setLineWidth(2.0)
            cg.setLineDash(phase: 0, lengths: [8, 6])
            cg.strokeEllipse(in: CGRect(x: 4, y: 4, width: 120, height: 120))
        }
        cachedBrushPadTexture = img
        return img
    }

    private func towerBaseDecalTexture() -> UIImage {
        if let hit = cachedTowerRangeTexture { return hit }
        let size = CGSize(width: 256, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.75).cgColor)
            cg.setLineWidth(4.0)
            cg.strokeEllipse(in: CGRect(x: 56, y: 56, width: 144, height: 144))

            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.35).cgColor)
            cg.setLineWidth(2.5)
            cg.setLineDash(phase: 0, lengths: [14, 10])
            cg.strokeEllipse(in: CGRect(x: 10, y: 10, width: 236, height: 236))
        }
        cachedTowerRangeTexture = img
        return img
    }
}
