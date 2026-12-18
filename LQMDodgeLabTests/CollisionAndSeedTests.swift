import XCTest
import simd
@testable import LQMDodgeLab

final class CollisionAndSeedTests: XCTestCase {
    func testAllSixteenHeroesAndFourPlayableChampionsHaveValidAvatars() {
        let heroes = HeroSkillDefinition.allSixteen
        XCTAssertEqual(heroes.count, 16)
        XCTAssertEqual(Set(heroes.map(\.id)).count, 16)

        for hero in heroes {
            XCTAssertGreaterThan(hero.telegraphDuration, 0.2)
            XCTAssertGreaterThan(hero.hitRadius, 0)
            let avatar = HeroAvatarRenderer.shared.avatar(for: hero, size: 96)
            XCTAssertGreaterThan(avatar.size.width, 0)
        }

        let playables = PlayableHeroDefinition.allPlayable
        XCTAssertEqual(playables.count, 4)
        for p in playables {
            let avatar = HeroAvatarRenderer.shared.avatar(for: p, size: 96)
            XCTAssertGreaterThan(avatar.size.width, 0)
            let rig = Arena3DAssets.shared.buildPlayableHeroRig(hero: p, hitboxRadiusSim: 13)
            XCTAssertFalse(rig.modelPivot.childNodes.isEmpty)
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

    func testSweptSegmentPreventsFastBulletTunneling() {
        let player = SIMD2<Float>(100, 100)
        let prevPos = SIMD2<Float>(0, 100)
        let nextPos = SIMD2<Float>(250, 100)

        XCTAssertTrue(CollisionMath.circleIntersectsSegment(center: player, radius: 27, segA: prevPos, segB: nextPos))
        XCTAssertFalse(CollisionMath.circleIntersectsSegment(center: SIMD2<Float>(100, 140), radius: 27, segA: prevPos, segB: nextPos))
    }

    func testOrientedCorridorCollision() {
        let origin = SIMD2<Float>(0, 0)
        let dir = CollisionMath.normalize(SIMD2<Float>(1, 1))
        let inside = dir * 100
        XCTAssertTrue(CollisionMath.circleIntersectsOrientedCorridor(center: inside, radius: 13, origin: origin, unitDir: dir, length: 300, halfWidth: 28))

        let perp = SIMD2<Float>(-dir.y, dir.x)
        let outside = dir * 100 + perp * 60
        XCTAssertFalse(CollisionMath.circleIntersectsOrientedCorridor(center: outside, radius: 13, origin: origin, unitDir: dir, length: 300, halfWidth: 28))
    }

    func testQuadraticBezierConvergesAtFocalPoint() {
        let p0 = SIMD2<Float>(0, 0)
        let p1 = SIMD2<Float>(100, 120)
        let p2 = SIMD2<Float>(200, 0)

        let start = CollisionMath.quadraticBezier(p0: p0, p1: p1, p2: p2, t: 0)
        let end = CollisionMath.quadraticBezier(p0: p0, p1: p1, p2: p2, t: 1)
        let mid = CollisionMath.quadraticBezier(p0: p0, p1: p1, p2: p2, t: 0.5)

        XCTAssertEqual(start.x, p0.x, accuracy: 0.001)
        XCTAssertEqual(end.x, p2.x, accuracy: 0.001)
        XCTAssertGreaterThan(mid.y, 50.0)
    }

    func testThermalManagerFPSGovernorStepsDownWhenWarmOrLowPower() {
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
        XCTAssertEqual(
            ThermalManager.computeEffectiveFPS(profile: .ecoCool, thermalLevel: .cool, isLowPowerMode: false, autoProtection: true, maxHardwareFPS: 120),
            45
        )
    }
}
