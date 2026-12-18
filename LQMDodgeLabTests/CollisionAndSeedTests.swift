import XCTest
import SceneKit
import simd
@testable import LQMDodgeLab

final class CollisionAndSeedTests: XCTestCase {
    func testAllSixteenHeroesAndFourPlayableChampionsHaveValidAvatarsAnd1to1MeterProfiles() {
        let heroes = HeroSkillDefinition.allSixteen
        XCTAssertEqual(heroes.count, 16)
        XCTAssertEqual(Set(heroes.map(\.id)).count, 16)

        for hero in heroes {
            XCTAssertGreaterThan(hero.telegraphDuration, 0.2)
            XCTAssertGreaterThan(hero.hitRadius, 0)
            let avatar = HeroAvatarRenderer.shared.avatar(for: hero, size: 96)
            XCTAssertGreaterThan(avatar.size.width, 0)

            let meterProfile = MOBASkillMeterProfile.from(hero: hero)
            XCTAssertGreaterThan(meterProfile.telegraphSeconds, 0.15)
            XCTAssertGreaterThan(meterProfile.radiusMeters, 0.20)
            XCTAssertGreaterThan(meterProfile.rangeMeters, 5.0)
        }

        // Kiểm tra 3 thông số Benchmark chuẩn 1:1m
        let grakk = MOBASkillMeterProfile.from(hero: HeroSkillDefinition.byID("grakk_hook")!)
        XCTAssertEqual(grakk.speedMetersPerSec, 20.0, accuracy: 0.05)
        XCTAssertTrue(grakk.isChainedHook)

        let elsu = MOBASkillMeterProfile.from(hero: HeroSkillDefinition.byID("elsu_snipe")!)
        XCTAssertEqual(elsu.sniperLockWindowSeconds, 0.30, accuracy: 0.01)

        let playables = PlayableHeroDefinition.allPlayable
        XCTAssertEqual(playables.count, 4)
        for p in playables {
            let avatar = HeroAvatarRenderer.shared.avatar(for: p, size: 96)
            XCTAssertGreaterThan(avatar.size.width, 0)

            let visual = LocalModelLoader.shared.makeHeroVisualInstance(for: p)
            XCTAssertEqual(visual.normalization.normalizedHeightMeters, 1.80, accuracy: 0.01)
            XCTAssertFalse(visual.modelNode.childNodes.isEmpty)
        }
    }

    func testMOBAMapConfig1to1MeterMidLaneDimensionsBrushesAndWallSliding() {
        XCTAssertEqual(MOBAMapConfig.heroHeight, 1.80, accuracy: 0.001)
        XCTAssertTrue((0.45...0.50).contains(MOBAMapConfig.defaultHeroHitboxRadius))
        XCTAssertTrue((8.0...9.0).contains(MOBAMapConfig.laneWidth))
        XCTAssertTrue((24.0...26.0).contains(MOBAMapConfig.towerDistance))
        XCTAssertEqual(MOBAMapConfig.riverOpeningWidth, 6.0, accuracy: 0.01)
        XCTAssertEqual(MOBAMapConfig.brushZones.count, 4)

        let towerDist = simd_distance(MOBAMapConfig.blueTowerPositionXZ, MOBAMapConfig.redTowerPositionXZ)
        XCTAssertEqual(towerDist, 25.0, accuracy: 0.02)

        // Chuyển đổi khứ hồi hệ tọa độ (along, across) <-> World XZ
        let sampleWorld = MOBAMapConfig.laneToWorld(along: 4.5, across: -2.2)
        let roundTrip = MOBAMapConfig.worldToLane(sampleWorld)
        XCTAssertEqual(roundTrip.along, 4.5, accuracy: 0.001)
        XCTAssertEqual(roundTrip.across, -2.2, accuracy: 0.001)

        // Kiểm tra nhận diện ẩn thân trong 4 Bụi Cỏ ven sông
        for brush in MOBAMapConfig.brushZones {
            XCTAssertTrue(MOBAMapConfig.isInsideBrush(brush.centerXZ, radius: 0.48))
        }
        XCTAssertFalse(MOBAMapConfig.isInsideBrush(.zero, radius: 0.48))

        // Kiểm tra trượt tường mượt mà không dính góc (non-sticky wall sliding)
        let start = MOBAMapConfig.laneToWorld(along: 5.0, across: 3.6)
        let diagonalPushIntoWall = MOBAMapConfig.laneToWorld(along: 6.5, across: 5.8)
        let slid = MOBAMapConfig.resolveWalkablePosition(
            from: start,
            to: diagonalPushIntoWall,
            radius: MOBAMapConfig.defaultHeroHitboxRadius
        )
        let slidLane = MOBAMapConfig.worldToLane(slid)
        XCTAssertGreaterThan(slidLane.along, 6.2, "Tướng phải giữ nguyên thành phần trượt dọc đường giữa khi ép chéo vào vách đá")
        XCTAssertLessThanOrEqual(slidLane.across, MOBAMapConfig.halfLaneWidth - MOBAMapConfig.defaultHeroHitboxRadius + 0.01)
        XCTAssertTrue(MOBAMapConfig.isPositionWalkable(slid, radius: MOBAMapConfig.defaultHeroHitboxRadius))
    }

    func testMOBACameraRigOpticalFOVPitchAnd15MeterGroundSpan() {
        let rig = MOBACameraRig(viewportAspect: 2.165)
        XCTAssertTrue((38.0...42.0).contains(rig.fieldOfViewDegrees))
        XCTAssertTrue((52.0...56.0).contains(rig.pitchDegrees))
        XCTAssertTrue((14.0...16.0).contains(rig.targetHorizontalGroundSpan))

        let halfVFOV = (rig.fieldOfViewDegrees * 0.5) * (.pi / 180.0)
        let computedHorizontalSpan = 2.0 * rig.focusDistanceMeters * tan(halfVFOV) * rig.viewportAspect
        XCTAssertEqual(computedHorizontalSpan, rig.targetHorizontalGroundSpan, accuracy: 0.02)

        // Kiểm tra chuyển đổi vector cảm ứng 2D sang mặt đất 3D XZ
        let rightDir = rig.screenInputToWorldDirection(SIMD2<Float>(1.0, 0.0))
        let downDir = rig.screenInputToWorldDirection(SIMD2<Float>(0.0, 1.0))
        XCTAssertEqual(simd_length(rightDir), 1.0, accuracy: 0.001)
        XCTAssertEqual(simd_length(downDir), 1.0, accuracy: 0.001)
        XCTAssertEqual(simd_dot(rightDir, downDir), 0.0, accuracy: 0.001)
    }

    func testMOBAMovementControllerZeroInertiaBootsSpeedAndDecoupledCylinderHitbox() {
        let controller = MOBAMovementController()
        XCTAssertEqual(controller.hitbox.radius, 0.48, accuracy: 0.001)
        XCTAssertEqual(controller.hitbox.height, 1.80, accuracy: 0.001)
        XCTAssertEqual(controller.hitbox.baseY, 0.0, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(controller.turnRateRadiansPerSec, 30.0)

        // Tốc chạy gốc 5.35 m/s (~380 MS) & Giày 6.20 m/s (~440 MS)
        XCTAssertEqual(controller.configuredMoveSpeedMetersPerSec, 5.35, accuracy: 0.01)
        controller.bootsEnabled = true
        XCTAssertEqual(controller.configuredMoveSpeedMetersPerSec, 6.20, accuracy: 0.01)

        // Di chuyển 1 bước rồi nhả Joystick -> dừng ngay về đúng 0 m/s trong cùng khung hình (Zero Inertia)
        let forward = MOBAMapConfig.laneAxis
        controller.update(dt: 0.05, worldMoveDirection: forward)
        XCTAssertEqual(controller.currentSpeedMetersPerSec, 6.20, accuracy: 0.02)
        XCTAssertEqual(controller.hitbox.centerXZ, controller.positionXZ)

        controller.update(dt: 0.016, worldMoveDirection: .zero)
        XCTAssertEqual(controller.currentSpeedMetersPerSec, 0.0, accuracy: 0.0001)
        XCTAssertEqual(controller.velocityXZ, .zero)

        // Ngoặt ngược 180 độ tức thì không trễ quán tính
        controller.update(dt: 0.016, worldMoveDirection: -forward)
        XCTAssertGreaterThan(simd_dot(controller.velocityXZ, -forward), 6.15)

        // Kiểm tra va chạm trụ tách rời khỏi SCNNode (chống xuyên đạn tốc độ cao 42 m/s)
        var box = MOBACylinderHitbox(centerXZ: SIMD2<Float>(2.0, 2.0), radius: 0.48)
        XCTAssertTrue(box.intersectsSegment(segA: SIMD2<Float>(0.0, 2.0), segB: SIMD2<Float>(5.0, 2.0), projectileRadius: 0.42))
        XCTAssertFalse(box.intersectsSegment(segA: SIMD2<Float>(0.0, 4.0), segB: SIMD2<Float>(5.0, 4.0), projectileRadius: 0.42))
        box.centerXZ = SIMD2<Float>(0.0, 2.55)
        XCTAssertTrue(box.isNearMissCircle(center: .zero, radius: 1.90, marginMeters: 0.36))
    }

    func testLocalModelLoaderAutoScalesArbitraryHierarchyTo180mWithFeetAtGroundZero() {
        let importedCharacter = SCNNode()

        // Giả lập model xuất từ Blender theo đơn vị centimet (cao 180 đơn vị, chân lơ lửng ở y = -35, lệch tâm X/Z)
        let legs = SCNNode(geometry: SCNBox(width: 45.0, height: 90.0, length: 30.0, chamferRadius: 0))
        legs.position = SCNVector3(18.0, 10.0, -24.0) // y từ -35 đến +55

        let torsoAndHead = SCNNode(geometry: SCNBox(width: 60.0, height: 90.0, length: 36.0, chamferRadius: 0))
        torsoAndHead.position = SCNVector3(18.0, 100.0, -24.0) // y từ +55 đến +145 (tổng cao = 180.0 đơn vị)

        importedCharacter.addChildNode(legs)
        importedCharacter.addChildNode(torsoAndHead)

        let norm = LocalModelLoader.normalizeCharacterNode(importedCharacter, targetHeight: 1.80)
        XCTAssertEqual(norm.rawHeightMeters, 180.0, accuracy: 0.05)
        XCTAssertEqual(norm.appliedUniformScale, 0.01, accuracy: 0.0005)
        XCTAssertEqual(norm.normalizedHeightMeters, 1.80, accuracy: 0.005)

        let postBounds = LocalModelLoader.computeExactHierarchyBounds(of: importedCharacter)
        XCTAssertNotNil(postBounds)
        if let postBounds {
            let finalHeight = postBounds.max.y - postBounds.min.y
            let centerX = (postBounds.min.x + postBounds.max.x) * 0.5
            let centerZ = (postBounds.min.z + postBounds.max.z) * 0.5
            XCTAssertEqual(finalHeight, 1.80, accuracy: 0.005)
            XCTAssertEqual(postBounds.min.y, 0.0, accuracy: 0.005, "Đế bàn chân phải chạm chính xác mặt đất y = 0.0")
            XCTAssertEqual(centerX, 0.0, accuracy: 0.005)
            XCTAssertEqual(centerZ, 0.0, accuracy: 0.005)
        }
    }

    func testDailyChallengeSeedIsDeterministic() {
        let seedA = SplitMix64Generator.seed(forDateKey: "2026-12-18")
        let seedB = SplitMix64Generator.seed(forDateKey: "2026-12-18")
        let seedOther = SplitMix64Generator.seed(forDateKey: "2026-12-19")

        XCTAssertEqual(seedA, seedB)
        XCTAssertNotEqual(seedA, seedOther)

        var gen1 = SplitMix64Generator(seed: seedA)
        var gen2 = SplitMix64Generator(seed: seedB)
        for _ in 0..<50 {
            XCTAssertEqual(gen1.next(), gen2.next())
        }
    }

    func testSweptSegmentOrientedCorridorAndBezierMathInMeters() {
        let player = SIMD2<Float>(2.5, 2.5)
        let prevPos = SIMD2<Float>(0.0, 2.5)
        let nextPos = SIMD2<Float>(6.0, 2.5)

        XCTAssertTrue(CollisionMath.circleIntersectsSegment(center: player, radius: 0.90, segA: prevPos, segB: nextPos))
        XCTAssertFalse(CollisionMath.circleIntersectsSegment(center: SIMD2<Float>(2.5, 4.0), radius: 0.90, segA: prevPos, segB: nextPos))

        let origin = SIMD2<Float>(0, 0)
        let dir = CollisionMath.normalize(SIMD2<Float>(1, 1))
        let inside = dir * 5.0
        XCTAssertTrue(CollisionMath.circleIntersectsOrientedCorridor(center: inside, radius: 0.48, origin: origin, unitDir: dir, length: 15.0, halfWidth: 1.05))

        let perp = SIMD2<Float>(-dir.y, dir.x)
        let outside = dir * 5.0 + perp * 2.2
        XCTAssertFalse(CollisionMath.circleIntersectsOrientedCorridor(center: outside, radius: 0.48, origin: origin, unitDir: dir, length: 15.0, halfWidth: 1.05))

        let p0 = SIMD2<Float>(0, 0)
        let p1 = SIMD2<Float>(4.0, 5.0)
        let p2 = SIMD2<Float>(8.0, 0)
        let mid = CollisionMath.quadraticBezier(p0: p0, p1: p1, p2: p2, t: 0.5)
        XCTAssertGreaterThan(mid.y, 2.0)
    }

    func testThermalManagerFPSAndSoftShadowGovernors() {
        XCTAssertEqual(
            ThermalManager.computeEffectiveFPS(profile: .highRefresh, thermalLevel: .cool, isLowPowerMode: false, autoProtection: true, maxHardwareFPS: 120),
            120
        )
        XCTAssertEqual(
            ThermalManager.computeEffectiveFPS(profile: .highRefresh, thermalLevel: .warm, isLowPowerMode: false, autoProtection: true, maxHardwareFPS: 120),
            60
        )
        XCTAssertEqual(
            ThermalManager.computeEffectiveFPS(profile: .balanced, thermalLevel: .hot, isLowPowerMode: false, autoProtection: true, maxHardwareFPS: 120),
            45
        )
        XCTAssertEqual(
            ThermalManager.computeEffectiveFPS(profile: .highRefresh, thermalLevel: .critical, isLowPowerMode: false, autoProtection: true, maxHardwareFPS: 120),
            30
        )
        XCTAssertFalse(
            MOBAEnvironmentBuilder.shouldEnableSoftShadows(
                allowSoftShadows: false,
                thermal: ThermalManager.shared,
                settings: PerformanceSettings.shared
            )
        )
    }
}
