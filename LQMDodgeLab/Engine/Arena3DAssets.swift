import SceneKit
import UIKit

/// Quản lý toàn bộ texture, vật liệu và mô hình 3D dùng chung (khởi tạo 1 lần duy nhất)
/// giúp SceneKit batching mượt mà trên Metal và không làm nóng GPU iPhone.
final class Arena3DAssets {
    static let shared = Arena3DAssets()

    /// Hệ số quy đổi từ tọa độ mô phỏng (pt) sang mét trong không gian 3D SceneKit.
    static let worldScale: Float = 0.025

    let contactShadowTexture: UIImage
    let magicRingTexture: UIImage
    let magicFillTexture: UIImage
    let aimArrowTexture: UIImage
    let corridorTexture: UIImage

    private var cachedGroundTexture: UIImage?
    private var cachedGroundPureDark: Bool = true

    private init() {
        contactShadowTexture = Self.makeContactShadowTexture()
        magicRingTexture = Self.makeMagicCircleRingTexture()
        magicFillTexture = Self.makeMagicFillTexture()
        aimArrowTexture = Self.makeAimCorridorTexture()
        corridorTexture = Self.makeCorridorWarningTexture()
    }

    // MARK: - 3D Battlefield Construction

    func buildBattlefield(in root: SCNNode, halfWidthSim: Float, halfDepthSim: Float, oledPureDark: Bool) {
        let w = CGFloat(halfWidthSim * 2 * Self.worldScale)
        let d = CGFloat(halfDepthSim * 2 * Self.worldScale)

        // 1. Ánh sáng MOBA tối ưu (KHÔNG bật shadow map thời gian thực để tiết kiệm ~60% tải GPU!)
        let sunNode = SCNNode()
        let sun = SCNLight()
        sun.type = .directional
        sun.intensity = 980
        sun.color = UIColor(red: 0.94, green: 0.96, blue: 1.0, alpha: 1.0)
        sun.castsShadow = false
        sunNode.light = sun
        sunNode.eulerAngles = SCNVector3(-Float.pi * 0.36, Float.pi * 0.18, 0)
        root.addChildNode(sunNode)

        let ambientNode = SCNNode()
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = oledPureDark ? 460 : 560
        ambient.color = UIColor(red: 0.58, green: 0.70, blue: 0.92, alpha: 1.0)
        ambientNode.light = ambient
        root.addChildNode(ambientNode)

        // 2. Mặt sàn đá cổ ngữ 3D của Đấu Trường Liên Quân
        let floorGeo = SCNBox(width: w + 1.6, height: 0.5, length: d + 1.6, chamferRadius: 0.08)
        let topMat = SCNMaterial()
        topMat.lightingModel = .lambert
        topMat.diffuse.contents = arenaGroundTexture(oledPureDark: oledPureDark)
        topMat.writesToDepthBuffer = true

        let sideMat = SCNMaterial()
        sideMat.lightingModel = .lambert
        sideMat.diffuse.contents = UIColor(red: 0.07, green: 0.10, blue: 0.17, alpha: 1.0)

        // SCNBox materials: [front, right, back, left, top, bottom]
        floorGeo.materials = [sideMat, sideMat, sideMat, sideMat, topMat, sideMat]
        let floorNode = SCNNode(geometry: floorGeo)
        floorNode.name = "arena_floor_slab"
        floorNode.position = SCNVector3(0, -0.25, 0)
        root.addChildNode(floorNode)

        // 3. Viền đá thánh đường bao quanh đấu trường + dải tinh thể phát sáng như đường sông Liên Quân
        let borderMat = SCNMaterial()
        borderMat.lightingModel = .blinn
        borderMat.diffuse.contents = UIColor(red: 0.13, green: 0.18, blue: 0.28, alpha: 1.0)
        borderMat.specular.contents = UIColor(white: 0.35, alpha: 1.0)

        let runeStripMat = SCNMaterial()
        runeStripMat.lightingModel = .constant
        runeStripMat.diffuse.contents = UIColor(red: 0.18, green: 0.78, blue: 0.96, alpha: 0.85)

        let halfW = Float(w * 0.5) + 0.35
        let halfD = Float(d * 0.5) + 0.35
        let curbThickness: CGFloat = 0.42
        let curbHeight: CGFloat = 0.34

        let northSouthGeo = SCNBox(width: w + 1.1, height: curbHeight, length: curbThickness, chamferRadius: 0.06)
        northSouthGeo.materials = [borderMat]
        for zSign in [Float(-1), Float(1)] {
            let wall = SCNNode(geometry: northSouthGeo)
            wall.position = SCNVector3(0, Float(curbHeight * 0.5), zSign * halfD)
            root.addChildNode(wall)

            let stripGeo = SCNBox(width: w + 0.4, height: 0.05, length: 0.08, chamferRadius: 0.02)
            stripGeo.materials = [runeStripMat]
            let strip = SCNNode(geometry: stripGeo)
            strip.position = SCNVector3(0, Float(curbHeight) + 0.02, zSign * (halfD - 0.10 * zSign))
            root.addChildNode(strip)
        }

        let eastWestGeo = SCNBox(width: curbThickness, height: curbHeight, length: d + 0.5, chamferRadius: 0.06)
        eastWestGeo.materials = [borderMat]
        for xSign in [Float(-1), Float(1)] {
            let wall = SCNNode(geometry: eastWestGeo)
            wall.position = SCNVector3(xSign * halfW, Float(curbHeight * 0.5), 0)
            root.addChildNode(wall)

            let stripGeo = SCNBox(width: 0.08, height: 0.05, length: d + 0.2, chamferRadius: 0.02)
            stripGeo.materials = [runeStripMat]
            let strip = SCNNode(geometry: stripGeo)
            strip.position = SCNVector3(xSign * (halfW - 0.10 * xSign), Float(curbHeight) + 0.02, 0)
            root.addChildNode(strip)
        }

        // 4. Bốn trụ tháp pha lê MOBA ở 4 góc đấu trường
        let crystalMat = SCNMaterial()
        crystalMat.lightingModel = .constant
        crystalMat.diffuse.contents = UIColor(red: 0.22, green: 0.88, blue: 1.0, alpha: 0.95)

        let goldMat = SCNMaterial()
        goldMat.lightingModel = .blinn
        goldMat.diffuse.contents = UIColor(red: 0.85, green: 0.70, blue: 0.30, alpha: 1.0)

        for xSign in [Float(-1), Float(1)] {
            for zSign in [Float(-1), Float(1)] {
                let tower = buildCornerPillar(stoneMat: borderMat, goldMat: goldMat, crystalMat: crystalMat)
                tower.position = SCNVector3(xSign * (halfW + 0.15), 0, zSign * (halfD + 0.15))
                root.addChildNode(tower)
            }
        }
    }

    func updateGroundFloorTheme(in root: SCNNode, oledPureDark: Bool) {
        guard let slab = root.childNode(withName: "arena_floor_slab", recursively: false),
              let box = slab.geometry as? SCNBox,
              box.materials.count >= 5 else { return }
        box.materials[4].diffuse.contents = arenaGroundTexture(oledPureDark: oledPureDark)
    }

    private func buildCornerPillar(stoneMat: SCNMaterial, goldMat: SCNMaterial, crystalMat: SCNMaterial) -> SCNNode {
        let root = SCNNode()

        let base = SCNCylinder(radius: 0.52, height: 0.55)
        base.radialSegmentCount = 8
        base.materials = [stoneMat]
        let baseNode = SCNNode(geometry: base)
        baseNode.position = SCNVector3(0, 0.275, 0)
        root.addChildNode(baseNode)

        let ring = SCNTorus(ringRadius: 0.42, pipeRadius: 0.05)
        ring.ringSegmentCount = 12
        ring.pipeSegmentCount = 6
        ring.materials = [goldMat]
        let ringNode = SCNNode(geometry: ring)
        ringNode.position = SCNVector3(0, 0.58, 0)
        root.addChildNode(ringNode)

        // Viên pha lê năng lượng lơ lửng trên đỉnh trụ giống trụ Liên Quân
        let topCone = SCNCone(topRadius: 0, bottomRadius: 0.24, height: 0.46)
        topCone.radialSegmentCount = 6
        topCone.materials = [crystalMat]
        let topNode = SCNNode(geometry: topCone)
        topNode.position = SCNVector3(0, 1.05, 0)

        let botCone = SCNCone(topRadius: 0.24, bottomRadius: 0, height: 0.30)
        botCone.radialSegmentCount = 6
        botCone.materials = [crystalMat]
        let botNode = SCNNode(geometry: botCone)
        botNode.position = SCNVector3(0, 0.68, 0)

        root.addChildNode(topNode)
        root.addChildNode(botNode)
        return root
    }

    // MARK: - 3D Character Hero Rig Builder (Player & 16 Enemy Heroes)

    struct Hero3DRig {
        let rootNode: SCNNode
        let modelPivot: SCNNode
        let hitboxRingNode: SCNNode
        let shieldDomeNode: SCNNode
        let overheadPlane: SCNPlane
        let overheadNode: SCNNode
    }

    func buildPlayableHeroRig(hero: PlayableHeroDefinition, hitboxRadiusSim: Float) -> Hero3DRig {
        buildCharacterRig(
            archetype: hero.archetype,
            primaryColor: hero.primaryColor.uiColor,
            secondaryColor: hero.secondaryColor.uiColor,
            hitboxRadiusSim: hitboxRadiusSim,
            isEnemyPhantom: false
        )
    }

    func buildEnemyCasterRig(enemy: HeroSkillDefinition) -> Hero3DRig {
        let rig = buildCharacterRig(
            archetype: enemy.archetype,
            primaryColor: enemy.color.uiColor,
            secondaryColor: UIColor(red: 0.16, green: 0.10, blue: 0.16, alpha: 1.0),
            hitboxRadiusSim: 14,
            isEnemyPhantom: true
        )
        rig.overheadPlane.firstMaterial?.diffuse.contents = HeroAvatarRenderer.shared.enemyCasterTag(enemy: enemy)
        return rig
    }

    private func buildCharacterRig(
        archetype: HeroVisualArchetype,
        primaryColor: UIColor,
        secondaryColor: UIColor,
        hitboxRadiusSim: Float,
        isEnemyPhantom: Bool
    ) -> Hero3DRig {
        let container = SCNNode()

        // 1. Bóng đổ tiếp xúc giả dưới chân (Contact Blob Shadow — nhìn 3D thật mà tốn 0% shadow map GPU!)
        let shadowPlane = SCNPlane(width: 0.95, height: 0.95)
        let shadowMat = SCNMaterial()
        shadowMat.lightingModel = .constant
        shadowMat.diffuse.contents = contactShadowTexture
        shadowMat.writesToDepthBuffer = false
        shadowMat.blendMode = .alpha
        shadowPlane.materials = [shadowMat]
        let shadowNode = SCNNode(geometry: shadowPlane)
        shadowNode.eulerAngles.x = -.pi * 0.5
        shadowNode.position = SCNVector3(0, 0.015, 0)
        container.addChildNode(shadowNode)

        // 2. Vòng tròn Hitbox dưới chân chuẩn MOBA
        let hitDiameter = CGFloat(hitboxRadiusSim * 2 * Self.worldScale)
        let ringPlane = SCNPlane(width: hitDiameter, height: hitDiameter)
        let ringMat = SCNMaterial()
        ringMat.lightingModel = .constant
        ringMat.diffuse.contents = magicRingTexture
        ringMat.multiply.contents = isEnemyPhantom
            ? UIColor(red: 1.0, green: 0.30, blue: 0.32, alpha: 0.85)
            : UIColor(red: 0.30, green: 0.95, blue: 1.0, alpha: 0.90)
        ringMat.writesToDepthBuffer = false
        ringMat.blendMode = .add
        ringPlane.materials = [ringMat]
        let ringNode = SCNNode(geometry: ringPlane)
        ringNode.eulerAngles.x = -.pi * 0.5
        ringNode.position = SCNVector3(0, 0.025, 0)
        container.addChildNode(ringNode)

        // 3. Mô hình nhân vật 3D (Low-poly sắc nét ~300 đa giác)
        let pivot = SCNNode()
        container.addChildNode(pivot)

        let armorMat = SCNMaterial()
        armorMat.lightingModel = .blinn
        armorMat.diffuse.contents = secondaryColor
        armorMat.specular.contents = UIColor(white: 0.5, alpha: 1.0)

        let accentMat = SCNMaterial()
        accentMat.lightingModel = .blinn
        accentMat.diffuse.contents = primaryColor
        accentMat.emission.contents = primaryColor.withAlphaComponent(0.38)

        let glowMat = SCNMaterial()
        glowMat.lightingModel = .constant
        glowMat.diffuse.contents = primaryColor

        let skinMat = SCNMaterial()
        skinMat.lightingModel = .lambert
        skinMat.diffuse.contents = UIColor(red: 0.93, green: 0.80, blue: 0.70, alpha: 1.0)

        let goldMat = SCNMaterial()
        goldMat.lightingModel = .blinn
        goldMat.diffuse.contents = UIColor(red: 0.96, green: 0.80, blue: 0.30, alpha: 1.0)
        goldMat.specular.contents = UIColor.white

        // Chân & ủng giáp
        let bootGeo = SCNCapsule(capRadius: 0.075, height: 0.42)
        bootGeo.radialSegmentCount = 8
        bootGeo.materials = [armorMat]
        for side in [Float(-0.12), Float(0.12)] {
            let leg = SCNNode(geometry: bootGeo)
            leg.position = SCNVector3(side, 0.22, 0)
            pivot.addChildNode(leg)
        }

        // Thân giáp chiến binh hình thang ngược
        let torsoGeo = SCNCone(topRadius: 0.24, bottomRadius: 0.14, height: 0.52)
        torsoGeo.radialSegmentCount = 10
        torsoGeo.materials = [armorMat]
        let torso = SCNNode(geometry: torsoGeo)
        torso.position = SCNVector3(0, 0.62, 0)
        pivot.addChildNode(torso)

        // Áo choàng chiến đấu phía sau lưng (-Z là sau lưng khi nhân vật nhìn hướng +Z; quy ước mặt trước là +Z)
        let capeGeo = SCNBox(width: 0.38, height: 0.62, length: 0.04, chamferRadius: 0.015)
        capeGeo.materials = [accentMat]
        let cape = SCNNode(geometry: capeGeo)
        cape.position = SCNVector3(0, 0.52, -0.17)
        cape.eulerAngles.x = 0.22
        pivot.addChildNode(cape)

        // Hai cầu vai giáp (Pauldrons)
        let pauldronGeo = SCNSphere(radius: 0.125)
        pauldronGeo.segmentCount = 10
        pauldronGeo.materials = [accentMat]
        for side in [Float(-0.27), Float(0.27)] {
            let p = SCNNode(geometry: pauldronGeo)
            p.position = SCNVector3(side, 0.82, 0)
            pivot.addChildNode(p)
        }

        // Ngọc năng lượng trước ngực (+Z là hướng mặt trước nhân vật)
        let coreGeo = SCNSphere(radius: 0.07)
        coreGeo.segmentCount = 8
        coreGeo.materials = [glowMat]
        let core = SCNNode(geometry: coreGeo)
        core.position = SCNVector3(0, 0.70, 0.18)
        pivot.addChildNode(core)

        // Đầu nhân vật + Mắt phát sáng
        let headGeo = SCNSphere(radius: 0.175)
        headGeo.segmentCount = 12
        headGeo.materials = [archetype == .twinCyberBlades || archetype == .hornedChainArmor ? armorMat : skinMat]
        let head = SCNNode(geometry: headGeo)
        head.position = SCNVector3(0, 1.05, 0.02)
        pivot.addChildNode(head)

        let visorGeo = SCNBox(width: 0.22, height: 0.055, length: 0.08, chamferRadius: 0.02)
        visorGeo.materials = [glowMat]
        let visor = SCNNode(geometry: visorGeo)
        visor.position = SCNVector3(0, 1.06, 0.16)
        pivot.addChildNode(visor)

        // Vũ khí & Phụ kiện 3D đặc trưng theo từng vị tướng!
        attachArchetype3DProps(to: pivot, archetype: archetype, glowMat: glowMat, goldMat: goldMat, armorMat: armorMat)

        // 4. Vòm cầu Băng Sương 3D (hiện khi bấm kỹ năng MIỄN)
        let domeGeo = SCNSphere(radius: 0.72)
        domeGeo.isGeodesic = true
        domeGeo.segmentCount = 14
        let domeMat = SCNMaterial()
        domeMat.lightingModel = .constant
        domeMat.diffuse.contents = UIColor(red: 1.0, green: 0.86, blue: 0.32, alpha: 0.34)
        domeMat.emission.contents = UIColor(red: 1.0, green: 0.92, blue: 0.50, alpha: 0.25)
        domeMat.writesToDepthBuffer = false
        domeMat.blendMode = .add
        domeGeo.materials = [domeMat]
        let domeNode = SCNNode(geometry: domeGeo)
        domeNode.position = SCNVector3(0, 0.68, 0)
        domeNode.isHidden = true
        container.addChildNode(domeNode)

        // 5. Thanh máu + Avatar chân dung nổi trên đầu nhân vật (luôn hướng về Camera 3D)
        let barW: CGFloat = isEnemyPhantom ? 1.55 : 1.78
        let barH: CGFloat = isEnemyPhantom ? 0.44 : 0.50
        let barPlane = SCNPlane(width: barW, height: barH)
        let barMat = SCNMaterial()
        barMat.lightingModel = .constant
        barMat.writesToDepthBuffer = false
        barMat.readsFromDepthBuffer = false
        barPlane.materials = [barMat]

        let barNode = SCNNode(geometry: barPlane)
        barNode.position = SCNVector3(0, isEnemyPhantom ? 1.62 : 1.70, 0)
        let billboard = SCNBillboardConstraint()
        billboard.freeAxes = .all
        barNode.constraints = [billboard]
        barNode.renderingOrder = 200
        container.addChildNode(barNode)

        return Hero3DRig(
            rootNode: container,
            modelPivot: pivot,
            hitboxRingNode: ringNode,
            shieldDomeNode: domeNode,
            overheadPlane: barPlane,
            overheadNode: barNode
        )
    }

    private func attachArchetype3DProps(
        to pivot: SCNNode,
        archetype: HeroVisualArchetype,
        glowMat: SCNMaterial,
        goldMat: SCNMaterial,
        armorMat: SCNMaterial
    ) {
        switch archetype {
        case .twinCyberBlades: // Nakroth: Song đao ánh sáng xanh ngọc hai tay + sừng chữ V
            let bladeGeo = SCNBox(width: 0.06, height: 0.08, length: 0.78, chamferRadius: 0.02)
            bladeGeo.materials = [glowMat]
            for side in [Float(-0.34), Float(0.34)] {
                let blade = SCNNode(geometry: bladeGeo)
                blade.position = SCNVector3(side, 0.62, 0.26)
                blade.eulerAngles.y = side < 0 ? 0.18 : -0.18
                pivot.addChildNode(blade)
            }
            let hornGeo = SCNCone(topRadius: 0, bottomRadius: 0.05, height: 0.28)
            hornGeo.materials = [glowMat]
            for side in [Float(-0.14), Float(0.14)] {
                let h = SCNNode(geometry: hornGeo)
                h.position = SCNVector3(side, 1.24, 0.06)
                h.eulerAngles.z = side < 0 ? 0.38 : -0.38
                pivot.addChildNode(h)
            }

        case .twinPistolBeret: // Violet: Song súng ngắn + mũ nồi xạ thủ
            let beretGeo = SCNSphere(radius: 0.19)
            beretGeo.segmentCount = 10
            beretGeo.materials = [glowMat]
            let beret = SCNNode(geometry: beretGeo)
            beret.scale = SCNVector3(1.05, 0.48, 1.05)
            beret.position = SCNVector3(0.03, 1.20, 0.02)
            pivot.addChildNode(beret)

            let gunGeo = SCNBox(width: 0.08, height: 0.11, length: 0.44, chamferRadius: 0.02)
            gunGeo.materials = [goldMat]
            for side in [Float(-0.30), Float(0.30)] {
                let gun = SCNNode(geometry: gunGeo)
                gun.position = SCNVector3(side, 0.68, 0.28)
                pivot.addChildNode(gun)
            }

        case .ninjaShurikenScarf: // Hayate: Vòng phi tiêu 4 cánh lớn lơ lửng sau lưng
            let bar1 = SCNBox(width: 0.76, height: 0.08, length: 0.04, chamferRadius: 0.01)
            bar1.materials = [glowMat]
            let n1 = SCNNode(geometry: bar1)
            n1.position = SCNVector3(0, 0.88, -0.24)
            n1.eulerAngles.z = .pi * 0.25
            pivot.addChildNode(n1)

            let n2 = SCNNode(geometry: bar1)
            n2.position = SCNVector3(0, 0.88, -0.24)
            n2.eulerAngles.z = -.pi * 0.25
            pivot.addChildNode(n2)

        case .angelGoldenWings, .fairyButterfly: // Lauriel & Krixi: Đôi cánh thiên sứ/bướm phát sáng 3D
            let wingGeo = SCNBox(width: 0.56, height: 0.68, length: 0.04, chamferRadius: 0.02)
            wingGeo.materials = [archetype == .angelGoldenWings ? goldMat : glowMat]
            for side in [Float(-1), Float(1)] {
                let wing = SCNNode(geometry: wingGeo)
                wing.position = SCNVector3(side * 0.36, 0.86, -0.18)
                wing.eulerAngles = SCNVector3(0.15, side * -0.42, side * -0.25)
                pivot.addChildNode(wing)
            }

        case .hoodedSniperVisor: // Elsu: Súng bắn tỉa dài hướng thẳng về mục tiêu
            let rifleGeo = SCNCylinder(radius: 0.045, height: 1.05)
            rifleGeo.radialSegmentCount = 8
            rifleGeo.materials = [armorMat]
            let rifle = SCNNode(geometry: rifleGeo)
            rifle.eulerAngles.x = .pi * 0.5
            rifle.position = SCNVector3(0.16, 0.74, 0.45)
            pivot.addChildNode(rifle)

        case .hornedChainArmor: // Grakk: Cặp sừng bò vàng + móc xích đỏ bên tay phải
            let hornGeo = SCNCone(topRadius: 0, bottomRadius: 0.075, height: 0.36)
            hornGeo.materials = [goldMat]
            for side in [Float(-0.18), Float(0.18)] {
                let h = SCNNode(geometry: hornGeo)
                h.position = SCNVector3(side, 1.24, 0.02)
                h.eulerAngles.z = side < 0 ? 0.55 : -0.55
                pivot.addChildNode(h)
            }
            let hookRing = SCNTorus(ringRadius: 0.16, pipeRadius: 0.04)
            hookRing.materials = [glowMat]
            let hook = SCNNode(geometry: hookRing)
            hook.position = SCNVector3(0.32, 0.66, 0.32)
            pivot.addChildNode(hook)

        case .solarArcherHalo, .astrolabeRingMage, .divineBlindfoldHalo: // Yorn, Dirak, Ilumia: Vòng thần quang vàng sau lưng
            let haloGeo = SCNTorus(ringRadius: 0.44, pipeRadius: 0.035)
            haloGeo.ringSegmentCount = 16
            haloGeo.pipeSegmentCount = 6
            haloGeo.materials = [goldMat]
            let halo = SCNNode(geometry: haloGeo)
            halo.eulerAngles.x = .pi * 0.5
            halo.position = SCNVector3(0, 0.94, -0.20)
            pivot.addChildNode(halo)

        default: // Các pháp sư/sát thủ còn lại: Cầu phép năng lượng lơ lửng trước tay + vương miện
            let orbGeo = SCNSphere(radius: 0.12)
            orbGeo.segmentCount = 10
            orbGeo.materials = [glowMat]
            let orb = SCNNode(geometry: orbGeo)
            orb.position = SCNVector3(0.28, 0.78, 0.28)
            pivot.addChildNode(orb)

            let crownGeo = SCNCone(topRadius: 0.14, bottomRadius: 0.10, height: 0.18)
            crownGeo.radialSegmentCount = 6
            crownGeo.materials = [goldMat]
            let crown = SCNNode(geometry: crownGeo)
            crown.position = SCNVector3(0, 1.24, 0.02)
            pivot.addChildNode(crown)
        }
    }

    // MARK: - Procedural 3D Textures (Cached Once)

    private func arenaGroundTexture(oledPureDark: Bool) -> UIImage {
        if let hit = cachedGroundTexture, cachedGroundPureDark == oledPureDark {
            return hit
        }

        let size = CGSize(width: 1024, height: 512)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let rect = CGRect(origin: .zero, size: size)

            // Nền đá thánh tích cổ đại tối dịu cho OLED
            let base = oledPureDark
                ? UIColor(red: 0.055, green: 0.080, blue: 0.130, alpha: 1.0)
                : UIColor(red: 0.095, green: 0.135, blue: 0.205, alpha: 1.0)
            cg.setFillColor(base.cgColor)
            cg.fill(rect)

            // Ánh sáng tâm sân nhẹ tạo chiều sâu như sông giữa bản đồ Liên Quân
            let center = CGPoint(x: 512, y: 256)
            let riverGlow = [
                UIColor(red: 0.14, green: 0.34, blue: 0.48, alpha: 0.34).cgColor,
                UIColor(red: 0.08, green: 0.16, blue: 0.26, alpha: 0.12).cgColor,
                UIColor.clear.cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: riverGlow, locations: [0.0, 0.55, 1.0]) {
                cg.drawRadialGradient(grad, startCenter: center, startRadius: 10, endCenter: center, endRadius: 420, options: [])
            }

            // Các ô gạch đá lớn khắc rãnh cổ ngữ
            let tile: CGFloat = 64
            cg.setStrokeColor(UIColor(red: 0.22, green: 0.38, blue: 0.56, alpha: 0.18).cgColor)
            cg.setLineWidth(1.5)
            for x in stride(from: CGFloat(0), through: size.width, by: tile) {
                cg.move(to: CGPoint(x: x, y: 0))
                cg.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: CGFloat(0), through: size.height, by: tile) {
                cg.move(to: CGPoint(x: 0, y: y))
                cg.addLine(to: CGPoint(x: size.width, y: y))
            }
            cg.strokePath()

            // Khung ranh giới di chuyển thực tế trên mặt đá
            let innerBorder = rect.insetBy(dx: 46, dy: 44)
            let borderPath = UIBezierPath(roundedRect: innerBorder, cornerRadius: 34)
            cg.setStrokeColor(UIColor(red: 0.24, green: 0.78, blue: 0.96, alpha: 0.42).cgColor)
            cg.setLineWidth(4.0)
            cg.addPath(borderPath.cgPath)
            cg.strokePath()

            // Pháp trận Rồng / Caesar ở chính giữa sân 3D
            for (r, alpha, width) in [(CGFloat(150), CGFloat(0.22), CGFloat(2.5)), (CGFloat(92), CGFloat(0.32), CGFloat(3.0)), (CGFloat(36), CGFloat(0.38), CGFloat(2.0))] {
                cg.setStrokeColor(UIColor(red: 0.88, green: 0.74, blue: 0.34, alpha: alpha).cgColor)
                cg.setLineWidth(width)
                cg.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            }

            // Hình thoi la bàn 4 hướng ở tâm đấu trường
            let compass = UIBezierPath()
            compass.move(to: CGPoint(x: center.x, y: center.y - 125))
            compass.addLine(to: CGPoint(x: center.x + 22, y: center.y))
            compass.addLine(to: CGPoint(x: center.x, y: center.y + 125))
            compass.addLine(to: CGPoint(x: center.x - 22, y: center.y))
            compass.close()
            cg.setStrokeColor(UIColor(red: 0.26, green: 0.84, blue: 0.98, alpha: 0.22).cgColor)
            cg.setLineWidth(2.0)
            cg.addPath(compass.cgPath)
            cg.strokePath()
        }

        cachedGroundTexture = img
        cachedGroundPureDark = oledPureDark
        return img
    }

    private static func makeContactShadowTexture() -> UIImage {
        let size = CGSize(width: 96, height: 96)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let c = CGPoint(x: 48, y: 48)
            let colors = [
                UIColor(white: 0.0, alpha: 0.62).cgColor,
                UIColor(white: 0.0, alpha: 0.26).cgColor,
                UIColor.clear.cgColor
            ] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.55, 1.0]) {
                cg.drawRadialGradient(g, startCenter: c, startRadius: 2, endCenter: c, endRadius: 46, options: [])
            }
        }
    }

    private static func makeMagicCircleRingTexture() -> UIImage {
        let size = CGSize(width: 192, height: 192)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.setStrokeColor(UIColor.white.cgColor)
            cg.setLineWidth(6.5)
            cg.strokeEllipse(in: CGRect(x: 8, y: 8, width: 176, height: 176))

            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.55).cgColor)
            cg.setLineWidth(2.5)
            cg.setLineDash(phase: 0, lengths: [14, 10])
            cg.strokeEllipse(in: CGRect(x: 22, y: 22, width: 148, height: 148))
        }
    }

    private static func makeMagicFillTexture() -> UIImage {
        let size = CGSize(width: 192, height: 192)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let c = CGPoint(x: 96, y: 96)
            let colors = [
                UIColor.white.withAlphaComponent(0.24).cgColor,
                UIColor.white.withAlphaComponent(0.56).cgColor,
                UIColor.white.withAlphaComponent(0.85).cgColor
            ] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.78, 1.0]) {
                cg.drawRadialGradient(g, startCenter: c, startRadius: 4, endCenter: c, endRadius: 92, options: [])
            }
        }
    }

    private static func makeAimCorridorTexture() -> UIImage {
        let size = CGSize(width: 128, height: 48)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor.white.withAlphaComponent(0.40).cgColor)
            cg.fill(CGRect(x: 0, y: 12, width: 100, height: 24))

            let head = UIBezierPath()
            head.move(to: CGPoint(x: 126, y: 24))
            head.addLine(to: CGPoint(x: 94, y: 4))
            head.addLine(to: CGPoint(x: 94, y: 44))
            head.close()
            cg.setFillColor(UIColor.white.withAlphaComponent(0.88).cgColor)
            cg.addPath(head.cgPath)
            cg.fillPath()
        }
    }

    private static func makeCorridorWarningTexture() -> UIImage {
        let size = CGSize(width: 128, height: 64)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor.white.withAlphaComponent(0.20).cgColor)
            cg.fill(CGRect(x: 0, y: 2, width: 128, height: 60))
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.92).cgColor)
            cg.setLineWidth(4.0)
            cg.move(to: CGPoint(x: 0, y: 3))
            cg.addLine(to: CGPoint(x: 128, y: 3))
            cg.move(to: CGPoint(x: 0, y: 61))
            cg.addLine(to: CGPoint(x: 128, y: 61))
            cg.strokePath()
        }
    }
}

/// Bộ Object Pool 3D cho các hiệu ứng mặt đất, đạn 3D và cột nổ 3D — không tạo/hủy mesh trong trận.
final class Node3DPool {
    private unowned let parent: SCNNode
    private let builder: () -> SCNNode
    private var available: [SCNNode] = []

    init(parent: SCNNode, prewarmCount: Int, builder: @escaping () -> SCNNode) {
        self.parent = parent
        self.builder = builder
        self.available.reserveCapacity(prewarmCount)
        for _ in 0..<prewarmCount {
            let n = builder()
            n.isHidden = true
            parent.addChildNode(n)
            available.append(n)
        }
    }

    func acquire() -> SCNNode {
        let node: SCNNode
        if let popped = available.popLast() {
            node = popped
        } else {
            node = builder()
            parent.addChildNode(node)
        }
        node.scale = SCNVector3(1, 1, 1)
        node.opacity = 1.0
        node.eulerAngles = SCNVector3Zero
        node.isHidden = false
        return node
    }

    func release(_ node: SCNNode?) {
        guard let node else { return }
        node.removeAllActions()
        node.isHidden = true
        available.append(node)
    }
}
