import XCTest
import simd
@testable import LQMDodgeLab

final class CollisionAndSeedTests: XCTestCase {
    func testAllSixteenHeroesHaveUniqueIDsAndValidParameters() {
        let heroes = HeroSkillDefinition.allSixteen
        XCTAssertEqual(heroes.count, 16)
        let uniqueIDs = Set(heroes.map(\.id))
        XCTAssertEqual(uniqueIDs.count, 16)
        for hero in heroes {
            XCTAssertGreaterThan(hero.telegraphDuration, 0.2)
            XCTAssertGreaterThan(hero.hitRadius, 0)
            XCTAssertGreaterThan(hero.baseScore, 0)
        }
    }

    func testDailyChallengeSeedIsDeterministic() {
        let seedA = SplitMix64Generator.seed(forDateKey: "2026-12-17")
        let seedB = SplitMix64Generator.seed(forDateKey: "2026-12-17")
        let seedOther = SplitMix64Generator.seed(forDateKey: "2026-12-18")

        XCTAssertEqual(seedA, seedB)
        XCTAssertNotEqual(seedA, seedOther)

        var gen1 = SplitMix64Generator(seed: seedA)
        var gen2 = SplitMix64Generator(seed: seedB)
        for _ in 0..<50 {
            XCTAssertEqual(gen1.next(), gen2.next())
        }
    }

    func testSweptSegmentPreventsFastBulletTunneling() {
        // Đạn Elsu bay qua tâm người chơi trong 1 frame dài ở 30 FPS
        let player = SIMD2<Float>(100, 100)
        let prevPos = SIMD2<Float>(0, 100)
        let nextPos = SIMD2<Float>(250, 100)

        XCTAssertTrue(CollisionMath.circleIntersectsSegment(center: player, radius: 27, segA: prevPos, segB: nextPos))
        XCTAssertFalse(CollisionMath.circleIntersectsSegment(center: SIMD2<Float>(100, 140), radius: 27, segA: prevPos, segB: nextPos))
    }

    func testOrientedCorridorCollision() {
        let origin = SIMD2<Float>(0, 0)
        let dir = CollisionMath.normalize(SIMD2<Float>(1, 1))
        // Điểm nằm ngay giữa hành lang chéo
        let inside = dir * 100
        XCTAssertTrue(CollisionMath.circleIntersectsOrientedCorridor(center: inside, radius: 13, origin: origin, unitDir: dir, length: 300, halfWidth: 28))

        // Điểm cách xa phương vuông góc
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
        // ProMotion trên iPhone 120Hz khi mát -> 120 FPS
        XCTAssertEqual(
            ThermalManager.computeEffectiveFPS(profile: .highRefresh, thermalLevel: .cool, isLowPowerMode: false, autoProtection: true, maxHardwareFPS: 120),
            120
        )
        // Khi máy bắt đầu hơi ấm -> tự hạ về 60 FPS
        XCTAssertEqual(
            ThermalManager.computeEffectiveFPS(profile: .highRefresh, thermalLevel: .warm, isLowPowerMode: false, autoProtection: true, maxHardwareFPS: 120),
            60
        )
        // Khi máy ấm (.hot) -> tự hạ về 45 FPS
        XCTAssertEqual(
            ThermalManager.computeEffectiveFPS(profile: .balanced, thermalLevel: .hot, isLowPowerMode: false, autoProtection: true, maxHardwareFPS: 120),
            45
        )
        // Khi máy quá nóng (.critical) -> khóa 30 FPS
        XCTAssertEqual(
            ThermalManager.computeEffectiveFPS(profile: .highRefresh, thermalLevel: .critical, isLowPowerMode: false, autoProtection: true, maxHardwareFPS: 120),
            30
        )
        // Khi bật Chế độ Nguồn điện thấp iOS -> tối đa 45 FPS
        XCTAssertEqual(
            ThermalManager.computeEffectiveFPS(profile: .balanced, thermalLevel: .cool, isLowPowerMode: true, autoProtection: true, maxHardwareFPS: 120),
            45
        )
        // Chế độ Siêu Mát -> luôn 45 FPS dù máy mát
        XCTAssertEqual(
            ThermalManager.computeEffectiveFPS(profile: .ecoCool, thermalLevel: .cool, isLowPowerMode: false, autoProtection: true, maxHardwareFPS: 120),
            45
        )
    }
}
