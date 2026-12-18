import Foundation
import SceneKit
import UIKit
import simd

// MARK: - Supporting Map Geometry Types (1:1 Meter Scale)

/// Đoạn tường đá biên đường giữa hoặc bờ sông trong hệ tọa độ mặt đất XZ (đơn vị: mét).
struct MOBAWallSegment: Equatable {
    let id: String
    let startXZ: SIMD2<Float>
    let endXZ: SIMD2<Float>
    /// Vector pháp tuyến đơn vị hướng vào vùng đất đi được.
    let normalXZ: SIMD2<Float>
}

/// Thông số Trụ Bảo Vệ Đường Giữa (Tier-1 Turret) trong hệ tọa độ 1.0 đơn vị = 1.0 mét.
struct MOBATowerZone: Equatable {
    enum Team: String, Equatable {
        case blue
        case red
    }

    let team: Team
    let along: Float
    let across: Float
    let centerXZ: SIMD2<Float>
    let baseRadius: Float
    let attackRangeRadius: Float
}

/// Vùng Bụi Cỏ Ven Sông (River Grass Brush) dùng cho cơ chế ẩn thân & tầm nhìn chiến thuật.
struct MOBABrushZone: Equatable, Identifiable {
    let id: String
    let along: Float
    let across: Float
    let centerXZ: SIMD2<Float>
    let radius: Float
}

// MARK: - 1:1 Meter Mid-Lane Map Configuration & Collision Resolver

/// Cấu hình chuẩn tỷ lệ 1:1 mét (1.0 SceneKit unit = 1.0m) cho khu vực Đường Giữa (Mid-Lane) chuẩn MOBA Liên Quân Mobile.
/// - Mặt đất là mặt phẳng `XZ` tại `y = 0.0` (`+Y` hướng lên trời).
/// - Đường giữa chạy chéo 45° từ Tây Nam (`-X, +Z`, Trụ Xanh) lên Đông Bắc (`+X, -Z`, Trụ Đỏ).
/// - Sông chạy vuông góc từ Đông Nam (`+X, +Z` -> `-riverAxis`) sang Tây Bắc (`-X, -Z` -> `+riverAxis`).
struct MOBAMapConfig {
    // MARK: - Shared 1:1 Meter World Contract Constants

    /// Chiều cao tiêu chuẩn của tướng trên mặt đất `y = 0.0` (mét).
    static let heroHeight: Float = 1.80

    /// Bán kính trụ va chạm mặc định của tướng (mét, nằm trong dải chuẩn 0.45m - 0.50m).
    static let defaultHeroHitboxRadius: Float = 0.48

    /// Trục dọc đường giữa (SW -> NE, góc 45°): đơn vị chuẩn hóa `(1/√2, -1/√2)`.
    static let laneAxis = SIMD2<Float>(0.70710677, -0.70710677)

    /// Trục ngang dòng sông vuông góc với đường giữa (SE -> NW): đơn vị chuẩn hóa `(-1/√2, -1/√2)`.
    static let riverAxis = SIMD2<Float>(-0.70710677, -0.70710677)

    /// Bề rộng mặt đường lát đá đường giữa (8.6m, nằm trong chuẩn 8m - 9m).
    static let laneWidth: Float = 8.6
    static let halfLaneWidth: Float = 4.3

    /// Khoảng cách tâm-đến-tâm giữa 2 Trụ bậc 1 đường giữa (25.0m, chuẩn 24m - 26m).
    static let towerDistance: Float = 25.0
    static let halfTowerDistance: Float = 12.5

    /// Bán kính chân đế vật lý của trụ (mét).
    static let towerBaseRadius: Float = 1.15

    /// Tầm bắn tham chiếu của trụ MOBA đường giữa (mét).
    static let towerAttackRangeRadius: Float = 7.75

    /// Giới hạn chiều dài vùng di chuyển dọc trục đường giữa (`along in [-11.2m, +11.2m]`).
    static let playableAlongLimit: Float = 11.2

    /// Độ rộng khe mở ra Sông ở hai bên sườn đường giữa (`along in [-3.0m, +3.0m]` -> rộng 6.0m).
    static let riverOpeningWidth: Float = 6.0
    static let halfRiverOpeningWidth: Float = 3.0

    /// Giới hạn bước ra vùng Sông hai bên Tây Bắc & Đông Nam (`abs(across) <= 7.6m`).
    static let riverMaxAcross: Float = 7.6

    /// Tọa độ cục bộ & bán kính của 4 Bụi Cỏ ven sông.
    static let brushAlongOffset: Float = 2.2
    static let brushAcrossOffset: Float = 4.8
    static let brushRadius: Float = 1.25

    // MARK: - Precomputed World XZ Landmarks

    /// Tâm Trụ bậc 1 Đội Xanh (góc Tây Nam: `-12.5m * laneAxis` ≈ `(-8.8388, +8.8388)`).
    static let blueTowerPositionXZ: SIMD2<Float> = laneToWorld(along: -halfTowerDistance, across: 0.0)

    /// Tâm Trụ bậc 1 Đội Đỏ (góc Đông Bắc: `+12.5m * laneAxis` ≈ `(+8.8388, -8.8388)`).
    static let redTowerPositionXZ: SIMD2<Float> = laneToWorld(along: halfTowerDistance, across: 0.0)

    /// Danh sách 2 Trụ bậc 1 hai đầu đường giữa.
    static let towers: [MOBATowerZone] = [
        MOBATowerZone(
            team: .blue,
            along: -halfTowerDistance,
            across: 0.0,
            centerXZ: blueTowerPositionXZ,
            baseRadius: towerBaseRadius,
            attackRangeRadius: towerAttackRangeRadius
        ),
        MOBATowerZone(
            team: .red,
            along: halfTowerDistance,
            across: 0.0,
            centerXZ: redTowerPositionXZ,
            baseRadius: towerBaseRadius,
            attackRangeRadius: towerAttackRangeRadius
        )
    ]

    /// Danh sách 8 đoạn tường đá bao quanh đường giữa & hẻm sông trong tọa độ thế giới `XZ`.
    static let stoneWallSegments: [MOBAWallSegment] = [
        // Sườn Tây Bắc (NW: across = +4.3m, mở khe sông tại along in [-3.0m, +3.0m])
        MOBAWallSegment(
            id: "wall_sw_nw_lane",
            startXZ: laneToWorld(along: -playableAlongLimit, across: halfLaneWidth),
            endXZ: laneToWorld(along: -halfRiverOpeningWidth, across: halfLaneWidth),
            normalXZ: -riverAxis
        ),
        MOBAWallSegment(
            id: "wall_sw_nw_river",
            startXZ: laneToWorld(along: -halfRiverOpeningWidth, across: halfLaneWidth),
            endXZ: laneToWorld(along: -halfRiverOpeningWidth, across: riverMaxAcross),
            normalXZ: laneAxis
        ),
        MOBAWallSegment(
            id: "wall_ne_nw_river",
            startXZ: laneToWorld(along: halfRiverOpeningWidth, across: riverMaxAcross),
            endXZ: laneToWorld(along: halfRiverOpeningWidth, across: halfLaneWidth),
            normalXZ: -laneAxis
        ),
        MOBAWallSegment(
            id: "wall_ne_nw_lane",
            startXZ: laneToWorld(along: halfRiverOpeningWidth, across: halfLaneWidth),
            endXZ: laneToWorld(along: playableAlongLimit, across: halfLaneWidth),
            normalXZ: -riverAxis
        ),

        // Sườn Đông Nam (SE: across = -4.3m, mở khe sông tại along in [-3.0m, +3.0m])
        MOBAWallSegment(
            id: "wall_sw_se_lane",
            startXZ: laneToWorld(along: -playableAlongLimit, across: -halfLaneWidth),
            endXZ: laneToWorld(along: -halfRiverOpeningWidth, across: -halfLaneWidth),
            normalXZ: riverAxis
        ),
        MOBAWallSegment(
            id: "wall_sw_se_river",
            startXZ: laneToWorld(along: -halfRiverOpeningWidth, across: -halfLaneWidth),
            endXZ: laneToWorld(along: -halfRiverOpeningWidth, across: -riverMaxAcross),
            normalXZ: laneAxis
        ),
        MOBAWallSegment(
            id: "wall_ne_se_river",
            startXZ: laneToWorld(along: halfRiverOpeningWidth, across: -riverMaxAcross),
            endXZ: laneToWorld(along: halfRiverOpeningWidth, across: -halfLaneWidth),
            normalXZ: -laneAxis
        ),
        MOBAWallSegment(
            id: "wall_ne_se_lane",
            startXZ: laneToWorld(along: halfRiverOpeningWidth, across: -halfLaneWidth),
            endXZ: laneToWorld(along: playableAlongLimit, across: -halfLaneWidth),
            normalXZ: riverAxis
        )
    ]

    /// 4 Bụi Cỏ ven sông tại `(along: ±2.2m, across: ±4.8m)`, bán kính `1.25m`.
    static let brushZones: [MOBABrushZone] = [
        MOBABrushZone(
            id: "brush_sw_nw",
            along: -brushAlongOffset,
            across: brushAcrossOffset,
            centerXZ: laneToWorld(along: -brushAlongOffset, across: brushAcrossOffset),
            radius: brushRadius
        ),
        MOBABrushZone(
            id: "brush_sw_se",
            along: -brushAlongOffset,
            across: -brushAcrossOffset,
            centerXZ: laneToWorld(along: -brushAlongOffset, across: -brushAcrossOffset),
            radius: brushRadius
        ),
        MOBABrushZone(
            id: "brush_ne_nw",
            along: brushAlongOffset,
            across: brushAcrossOffset,
            centerXZ: laneToWorld(along: brushAlongOffset, across: brushAcrossOffset),
            radius: brushRadius
        ),
        MOBABrushZone(
            id: "brush_ne_se",
            along: brushAlongOffset,
            across: -brushAcrossOffset,
            centerXZ: laneToWorld(along: brushAlongOffset, across: -brushAcrossOffset),
            radius: brushRadius
        )
    ]

    // MARK: - Coordinate Conversion Helpers

    /// Chuyển tọa độ cục bộ đường giữa `(along, across)` sang tọa độ mặt đất `XZ` (mét).
    @inline(__always)
    static func laneToWorld(along: Float, across: Float) -> SIMD2<Float> {
        laneAxis * along + riverAxis * across
    }

    /// Chiếu tọa độ mặt đất `XZ` (mét) sang hệ trục trực chuẩn `(along, across)` của đường giữa.
    @inline(__always)
    static func worldToLane(_ p: SIMD2<Float>) -> (along: Float, across: Float) {
        (along: simd_dot(p, laneAxis), across: simd_dot(p, riverAxis))
    }

    /// Tính góc xoay `eulerAngles.y` chuẩn hợp đồng hướng mặt `+Z` cục bộ nhìn về vector `dirXZ`.
    @inline(__always)
    static func facingYaw(for dirXZ: SIMD2<Float>) -> Float {
        atan2(dirXZ.x, dirXZ.y)
    }

    // MARK: - Brush Query Helpers

    /// Kiểm tra thực thể tại `pos` (bán kính `radius`) có đang đứng ẩn trong một trong 4 bụi cỏ sông hay không.
    /// Khi `radius > 0`, yêu cầu tâm tướng nằm gọn trong tán cỏ (`brush.radius - 0.25 * radius`) để không tính lố khi mới chạm mép ngoài.
    @inline(__always)
    static func isInsideBrush(_ pos: SIMD2<Float>, radius: Float = 0.0) -> Bool {
        activeBrush(containing: pos, radius: radius) != nil
    }

    /// Trả về bụi cỏ mà thực thể đang đứng bên trong (nếu có).
    static func activeBrush(containing pos: SIMD2<Float>, radius: Float = 0.0) -> MOBABrushZone? {
        let margin = min(max(0.0, radius) * 0.25, 0.25)
        for brush in brushZones {
            let effectiveRadius = max(0.25, brush.radius - margin)
            if CollisionMath.distanceSquared(pos, brush.centerXZ) <= effectiveRadius * effectiveRadius {
                return brush
            }
        }
        return nil
    }

    // MARK: - Walkability & Non-Sticky Wall / Tower Sliding

    /// Kiểm tra một điểm `pos` trên mặt đất `XZ` có hợp lệ hoàn toàn cho thực thể bán kính `radius` không.
    static func isPositionWalkable(_ pos: SIMD2<Float>, radius: Float = defaultHeroHitboxRadius) -> Bool {
        let r = max(0.0, radius)
        let (a, c) = worldToLane(pos)

        let maxAlong = max(0.1, playableAlongLimit - r)
        let maxAcross = max(0.1, riverMaxAcross - r)
        if abs(a) > maxAlong + 1e-4 || abs(c) > maxAcross + 1e-4 {
            return false
        }

        // Kiểm tra 4 khối tường đá ở 4 góc ngoài hình chữ thập (+)
        let ua = abs(a)
        let uc = abs(c)
        let closestWallA = max(halfRiverOpeningWidth, ua)
        let closestWallC = max(halfLaneWidth, uc)
        let da = ua - closestWallA
        let dc = uc - closestWallC
        if ua >= halfRiverOpeningWidth && uc >= halfLaneWidth {
            return false
        }
        if (da * da + dc * dc) < (r - 1e-4) * (r - 1e-4) {
            return false
        }

        // Kiểm tra va chạm với 2 chân trụ bậc 1
        let minTowerDist = towerBaseRadius + r - 1e-4
        let minTowerDistSq = minTowerDist * minTowerDist
        for towerAlong in [-halfTowerDistance, halfTowerDistance] {
            let tda = a - towerAlong
            let tdc = c
            if (tda * tda + tdc * tdc) < minTowerDistSq {
                return false
            }
        }

        return true
    }

    /// Giải va chạm trượt tường mượt mà (smooth wall-sliding) không dính góc (zero sticky corners)
    /// dọc theo các vách đá đường giữa, hẻm sông và bệ tròn của 2 Trụ bậc 1.
    static func resolveWalkablePosition(
        from: SIMD2<Float>,
        to: SIMD2<Float>,
        radius: Float = defaultHeroHitboxRadius
    ) -> SIMD2<Float> {
        let r = max(0.0, radius)
        let delta = to - from
        let distSq = CollisionMath.lengthSquared(delta)

        if distSq <= 1e-10 {
            let (a, c) = worldToLane(to)
            let (ra, rc) = projectLaneCoordinates(along: a, across: c, radius: r)
            return laneToWorld(along: ra, across: rc)
        }

        // Chia bước nhỏ (< bán kính hitbox) để trượt mượt quanh góc lồi (3.0, 4.3) và không xuyên tường khi lướt nhanh.
        let dist = sqrt(distSq)
        let maxStep: Float = max(0.14, min(0.20, r > 0.05 ? r * 0.42 : 0.18))
        let steps = max(1, min(32, Int(ceil(dist / maxStep))))

        let (startA, startC) = worldToLane(from)
        let (endA, endC) = worldToLane(to)
        var (curA, curC) = projectLaneCoordinates(along: startA, across: startC, radius: r)

        let stepDA = (endA - curA) / Float(steps)
        let stepDC = (endC - curC) / Float(steps)

        for _ in 0..<steps {
            let candA = curA + stepDA
            let candC = curC + stepDC
            (curA, curC) = projectLaneCoordinates(along: candA, across: candC, radius: r)
        }

        return laneToWorld(along: curA, across: curC)
    }

    /// Giải điểm đáp cho phép dịch chuyển tức thời (Tốc Biến / Flicker):
    /// - Nếu điểm đích đã nằm trong vùng đất hợp lệ (ví dụ Tốc Biến qua mép góc tường vào bụi cỏ sông), cho phép đáp đúng điểm đích.
    /// - Nếu điểm đích rơi vào trong lòng tường hoặc chân trụ, trượt/kẹp mượt tới sát mép vật cản gần nhất theo hướng dịch chuyển.
    static func resolveBlinkDestination(
        from: SIMD2<Float>,
        target: SIMD2<Float>,
        radius: Float = defaultHeroHitboxRadius
    ) -> SIMD2<Float> {
        if isPositionWalkable(target, radius: radius) {
            return target
        }
        return resolveWalkablePosition(from: from, to: target, radius: radius)
    }

    /// Chiếu 1 điểm `(along, across)` ra khỏi các khối tường đá hình chữ thập và 2 chân trụ tròn.
    private static func projectLaneCoordinates(
        along rawA: Float,
        across rawC: Float,
        radius r: Float
    ) -> (Float, Float) {
        let maxAlong = max(0.1, playableAlongLimit - r)
        let maxAcross = max(0.1, riverMaxAcross - r)

        var a = max(-maxAlong, min(maxAlong, rawA))
        var c = max(-maxAcross, min(maxAcross, rawC))

        // 1. Đẩy khỏi 4 khối tường đá góc (|along| >= 3.0 && |across| >= 4.3) với bo cung tròn bán kính r tại đỉnh góc
        (a, c) = pushOutOfQuadrantWalls(along: a, across: c, radius: r)

        // 2. Trượt mượt quanh chân đế tròn của 2 Trụ bậc 1 (along = ±12.5, across = 0)
        let minTowerDist = towerBaseRadius + r
        let minTowerDistSq = minTowerDist * minTowerDist
        for towerAlong in [-halfTowerDistance, halfTowerDistance] {
            let da = a - towerAlong
            let dc = c
            let dSq = da * da + dc * dc
            if dSq < minTowerDistSq {
                if dSq > 1e-8 {
                    let invD = 1.0 / sqrt(dSq)
                    a = towerAlong + da * invD * minTowerDist
                    c = dc * invD * minTowerDist
                } else {
                    a = towerAlong + (towerAlong > 0 ? -minTowerDist : minTowerDist)
                    c = 0.0
                }
            }
        }

        // 3. Kẹp bảo toàn biên sau khi trượt quanh trụ
        a = max(-maxAlong, min(maxAlong, a))
        c = max(-maxAcross, min(maxAcross, c))
        (a, c) = pushOutOfQuadrantWalls(along: a, across: c, radius: r)

        return (a, c)
    }

    @inline(__always)
    private static func pushOutOfQuadrantWalls(
        along a: Float,
        across c: Float,
        radius r: Float
    ) -> (Float, Float) {
        let sa: Float = a >= 0.0 ? 1.0 : -1.0
        let sc: Float = c >= 0.0 ? 1.0 : -1.0
        var ua = abs(a)
        var uc = abs(c)

        let wallA = halfRiverOpeningWidth // 3.0m
        let wallC = halfLaneWidth         // 4.3m

        if ua >= wallA && uc < wallC {
            // Đang ở lòng đường giữa, trượt dọc vách đá hai bên (không mất vận tốc dọc đường)
            if uc > wallC - r {
                uc = wallC - r
            }
        } else if uc >= wallC && ua < wallA {
            // Đang ở nhánh sông, trượt dọc bờ đá hẻm sông (không mất vận tốc dọc sông)
            if ua > wallA - r {
                ua = wallA - r
            }
        } else if ua < wallA && uc < wallC {
            // Quanh mũi góc lồi (3.0, 4.3): đẩy theo pháp tuyến xuyên tâm tạo cung lăn tròn mượt không khựng góc
            let da = ua - wallA // < 0
            let dc = uc - wallC // < 0
            let distSq = da * da + dc * dc
            if distSq < r * r {
                if distSq > 1e-8 {
                    let scale = r / sqrt(distSq)
                    ua = wallA + da * scale
                    uc = wallC + dc * scale
                } else {
                    let diag = r * 0.70710677
                    ua = wallA - diag
                    uc = wallC - diag
                }
            }
        } else {
            // Trường hợp điểm nằm sâu trong lòng khối tường đá: đẩy ra mặt tường gần nhất
            let penLane = uc - (wallC - r)
            let penRiver = ua - (wallA - r)
            if penLane <= penRiver {
                uc = wallC - r
            } else {
                ua = wallA - r
            }
        }

        return (sa * ua, sc * uc)
    }

    /// Sinh vị trí đứng tung chiêu hợp lý cho tướng địch ở rìa tầm nhìn (bụi cỏ sông, sau trụ, hoặc bậc tường hai bên) theo đơn vị mét.
    static func ambushCasterPosition(
        around targetXZ: SIMD2<Float>,
        angleRadians: Float,
        distanceMeters: Float = 9.0
    ) -> SIMD2<Float> {
        let clampedDist = max(5.5, min(13.5, distanceMeters))
        let offset = SIMD2<Float>(cos(angleRadians), sin(angleRadians)) * clampedDist
        let raw = targetXZ + offset
        let (a, c) = worldToLane(raw)
        return laneToWorld(
            along: max(-13.8, min(13.8, a)),
            across: max(-8.6, min(8.6, c))
        )
    }
}

// MARK: - Perspective MOBA Camera Controller (15.0m Ground Span, 54° Pitch, 40° FOV)

/// Bộ điều khiển Camera phối cảnh 3D chuẩn góc nhìn Liên Quân Mobile:
/// - `fieldOfView = 40.0°` (dải chuẩn 38°–42°), góc chúi `pitch = 54.0°` (`-0.9425 rad`, dải 52°–56°).
/// - Lệch góc nhìn nhẹ từ hướng Nam - Tây Nam (`yaw = -5.0°`) nhìn chéo lên Bắc - Đông Bắc để đường giữa SW->NE
///   chạy chéo từ góc dưới-trái lên góc trên-phải màn hình iPhone ngang, sông cắt chéo dưới-phải lên trên-trái.
/// - Tự động tính khoảng cách & độ cao chính xác để bề ngang mặt đất nhìn thấy tại tâm tiêu cự đạt chuẩn `~15.0m` (14m–16m).
final class MOBACameraRig {
    // MARK: - Tunable Optical Parameters

    /// Góc mở dọc của ống kính phối cảnh (`SCNCamera.fieldOfView`, độ).
    var fieldOfViewDegrees: Float {
        didSet {
            fieldOfViewDegrees = max(38.0, min(42.0, fieldOfViewDegrees))
        }
    }

    /// Alias thuận tiện cho `fieldOfViewDegrees` (`40.0°`).
    var fieldOfView: Float {
        get { fieldOfViewDegrees }
        set { fieldOfViewDegrees = newValue }
    }

    /// Góc chúi camera xuống mặt đất (độ dương, mặc định `54.0°` -> `eulerAngles.x ≈ -0.94248 rad`).
    var pitchDegrees: Float {
        didSet {
            pitchDegrees = max(52.0, min(64.0, pitchDegrees))
        }
    }

    /// Góc xoay ngang quanh trục `+Y` (độ, mặc định `-5.0°`: đặt camera lệch hướng SSW nhìn chéo lên NNE).
    var yawDegrees: Float

    /// Bề ngang vùng mặt đất nhìn thấy tại điểm hội tụ của tướng (mét, chuẩn `15.0m` trong khoảng `14m - 16m`).
    var targetHorizontalGroundSpan: Float {
        didSet {
            targetHorizontalGroundSpan = max(14.0, min(16.0, targetHorizontalGroundSpan))
        }
    }

    /// Tỷ lệ khung hình ngang `width / height` của viewport (mặc định ~2.165 cho màn hình iPhone ngang 19.5:9).
    var viewportAspect: Float {
        didSet {
            viewportAspect = max(1.33, min(2.40, viewportAspect))
        }
    }

    /// Độ nhạy bám mượt theo bước chân tướng (càng cao bám càng sát, không trễ khi Lướt / Tốc Biến).
    var followSharpness: Float = 11.5

    // MARK: - Computed Angles & Vectors

    /// Góc pitch theo radian âm của SceneKit (`-0.9424778 rad` ứng với `54.0°`).
    var pitchRadians: Float {
        -pitchDegrees * (.pi / 180.0)
    }

    /// Góc yaw theo radian quanh trục `+Y` thế giới.
    var yawRadians: Float {
        yawDegrees * (.pi / 180.0)
    }

    /// Khoảng cách đường chéo từ ống kính tới điểm tiêu cự trên mặt đất để đạt chính xác `targetHorizontalGroundSpan` (~15.0m).
    var focusDistanceMeters: Float {
        let halfVFOV = (fieldOfViewDegrees * 0.5) * (.pi / 180.0)
        let denom = max(0.25, 2.0 * tan(halfVFOV) * viewportAspect)
        return targetHorizontalGroundSpan / denom
    }

    /// Độ cao `Y` của camera phía trên mặt đất `y = 0.0` (mét).
    var cameraHeightMeters: Float {
        let p = pitchDegrees * (.pi / 180.0)
        return focusDistanceMeters * sin(p)
    }

    /// Khoảng lùi chiếu phẳng trên mặt đất `XZ` từ điểm tiêu cự về phía chân camera (mét).
    var groundBackOffsetMeters: Float {
        let p = pitchDegrees * (.pi / 180.0)
        return focusDistanceMeters * cos(p)
    }

    // MARK: - Runtime Follow & Micro-Shake State

    private var smoothedFocusPos = SIMD3<Float>(0, 0, 0)
    private var hasInitializedFocus: Bool = false

    private var shakeRemaining: Float = 0.0
    private var shakeTotalDuration: Float = 0.10
    private var shakeIntensityMeters: Float = 0.0
    private var shakePhase: Float = 0.0

    // MARK: - Init

    init(
        fieldOfViewDegrees: Float = 40.0,
        pitchDegrees: Float = 54.0,
        yawDegrees: Float = -5.0,
        targetHorizontalGroundSpan: Float = 15.0,
        viewportAspect: Float? = nil
    ) {
        self.fieldOfViewDegrees = max(38.0, min(42.0, fieldOfViewDegrees))
        self.pitchDegrees = max(52.0, min(64.0, pitchDegrees))
        self.yawDegrees = yawDegrees
        self.targetHorizontalGroundSpan = max(14.0, min(16.0, targetHorizontalGroundSpan))

        if let explicitAspect = viewportAspect {
            self.viewportAspect = max(1.33, min(2.40, explicitAspect))
        } else if Thread.isMainThread {
            self.viewportAspect = Self.detectLandscapeScreenAspect()
        } else {
            self.viewportAspect = 2.165
        }
    }

    private static func detectLandscapeScreenAspect() -> Float {
        let bounds: CGRect
        if let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first {
            bounds = windowScene.screen.bounds
        } else {
            bounds = CGRect(x: 0, y: 0, width: 852, height: 393)
        }
        let w = Float(max(bounds.width, bounds.height))
        let h = Float(max(1.0, min(bounds.width, bounds.height)))
        return max(1.33, min(2.40, w / h))
    }

    // MARK: - Camera Node Setup & Preset Application

    /// Khởi tạo & gắn `SCNCamera` phối cảnh tối ưu hiệu năng nhiệt độ cho `cameraNode`.
    func configureCamera(_ cameraNode: SCNNode, initialFocusPos: SIMD3<Float> = .zero) {
        let cam = cameraNode.camera ?? SCNCamera()
        cam.projectionDirection = .vertical
        cam.fieldOfView = CGFloat(fieldOfViewDegrees)
        cam.zNear = 0.5
        cam.zFar = 85.0
        cam.wantsHDR = false
        cam.wantsDepthOfField = false
        cameraNode.camera = cam

        snapToTarget(cameraNode: cameraNode, targetWorldPos: initialFocusPos)
    }

    /// Cập nhật tỷ lệ khung hình thực tế khi `SCNView` thay đổi kích thước layout.
    func updateViewportSize(width: CGFloat, height: CGFloat) {
        guard width > 10, height > 10 else { return }
        let landscapeW = Float(max(width, height))
        let landscapeH = Float(min(width, height))
        viewportAspect = landscapeW / max(1.0, landscapeH)
    }

    /// Hỗ trợ đồng bộ với `ArenaCameraPreset` có sẵn trong `PerformanceSettings`.
    func applyPreset(_ preset: ArenaCameraPreset) {
        switch preset {
        case .mobaStandard:
            fieldOfViewDegrees = 40.0
            pitchDegrees = 54.0
            targetHorizontalGroundSpan = 15.0
        case .tacticalHigh:
            fieldOfViewDegrees = 40.0
            pitchDegrees = 56.0
            targetHorizontalGroundSpan = 15.8
        }
    }

    /// Đặt tức thì vị trí và góc quay camera vào đúng mục tiêu (dùng khi bắt đầu hoặc reset ván đấu).
    func snapToTarget(cameraNode: SCNNode, targetWorldPos: SIMD3<Float>) {
        smoothedFocusPos = SIMD3<Float>(targetWorldPos.x, 0.0, targetWorldPos.z)
        hasInitializedFocus = true
        shakeRemaining = 0.0
        applyTransform(to: cameraNode, focusPos: smoothedFocusPos, shakeOffset: .zero)
    }

    // MARK: - Frame Update & Smooth Follow

    /// Cập nhật vị trí bám mượt & rung chấn va chạm cho `cameraNode` ở mỗi khung hình.
    func updateCamera(cameraNode: SCNNode, targetWorldPos: SIMD3<Float>, dt: Float) {
        if cameraNode.camera == nil {
            configureCamera(cameraNode, initialFocusPos: targetWorldPos)
            return
        }

        if abs(Float(cameraNode.camera?.fieldOfView ?? 0) - fieldOfViewDegrees) > 0.05 {
            cameraNode.camera?.fieldOfView = CGFloat(fieldOfViewDegrees)
        }

        let groundTarget = SIMD3<Float>(targetWorldPos.x, 0.0, targetWorldPos.z)
        if !hasInitializedFocus {
            smoothedFocusPos = groundTarget
            hasInitializedFocus = true
        } else {
            let clampedDT = max(0.0, min(dt, 0.1))
            let alpha = 1.0 - exp(-followSharpness * clampedDT)
            smoothedFocusPos += (groundTarget - smoothedFocusPos) * alpha
        }

        var shakeOffset = SIMD3<Float>.zero
        if shakeRemaining > 0.0 {
            let clampedDT = max(0.0, min(dt, 0.05))
            shakeRemaining = max(0.0, shakeRemaining - clampedDT)
            shakePhase += clampedDT
            let normalized = shakeRemaining / max(0.001, shakeTotalDuration)
            let envelope = normalized * normalized * shakeIntensityMeters

            let right = cameraRight3D
            let up = cameraUp3D
            let jitterX = sin(shakePhase * 68.0) * envelope
            let jitterY = cos(shakePhase * 54.0) * (envelope * 0.72)
            shakeOffset = right * jitterX + up * jitterY
        }

        applyTransform(to: cameraNode, focusPos: smoothedFocusPos, shakeOffset: shakeOffset)
    }

    /// Overload tiện lợi nhận tọa độ mặt đất `SIMD2<Float>(worldX, worldZ)`.
    func updateCamera(cameraNode: SCNNode, targetWorldPos: SIMD2<Float>, dt: Float) {
        updateCamera(
            cameraNode: cameraNode,
            targetWorldPos: SIMD3<Float>(targetWorldPos.x, 0.0, targetWorldPos.y),
            dt: dt
        )
    }

    /// Overload tiện lợi nhận trực tiếp `SCNVector3` từ `SCNNode.position`.
    func updateCamera(cameraNode: SCNNode, targetWorldPos: SCNVector3, dt: Float) {
        updateCamera(
            cameraNode: cameraNode,
            targetWorldPos: SIMD3<Float>(targetWorldPos.x, targetWorldPos.y, targetWorldPos.z),
            dt: dt
        )
    }

    // MARK: - Impact Micro-Shake

    /// Kích hoạt rung nhẹ camera khi tướng trúng đòn (mặc định `0.10s`, biên độ `~0.12m`).
    func triggerShake(intensity: Float = 0.12, duration: Float = 0.10) {
        let clampedIntensity = max(0.0, min(0.65, intensity))
        let clampedDuration = max(0.02, min(0.60, duration))
        if shakeRemaining > 0.0 {
            shakeIntensityMeters = max(shakeIntensityMeters, clampedIntensity)
            shakeRemaining = max(shakeRemaining, clampedDuration)
            shakeTotalDuration = max(shakeTotalDuration, clampedDuration)
        } else {
            shakeIntensityMeters = clampedIntensity
            shakeTotalDuration = clampedDuration
            shakeRemaining = clampedDuration
            shakePhase = 0.0
        }
    }

    // MARK: - 2D Screen Joystick -> 3D World XZ Direction Conversion

    /// Chuyển vector vuốt cảm ứng 2D trên màn hình UIKit `(dx, dy)` (`+dx` sang phải, `+dy` xuống dưới)
    /// sang vector hướng đơn vị trên mặt đất `XZ` (`SIMD2<Float>(worldX, worldZ)`),
    /// đồng bộ 100% với góc xoay `yaw` hiện tại của camera để hướng ngón cái khớp tuyệt đối với hướng chạy trên màn hình.
    func screenInputToWorldDirection(_ screenDelta: SIMD2<Float>) -> SIMD2<Float> {
        let lenSq = CollisionMath.lengthSquared(screenDelta)
        guard lenSq > 1e-6 else { return .zero }

        let invLen = 1.0 / sqrt(lenSq)
        let nx = screenDelta.x * invLen
        let ny = screenDelta.y * invLen

        let yaw = yawRadians
        let c = cos(yaw)
        let s = sin(yaw)

        // +nx (phải màn hình) -> camRightXZ = (cos(yaw), -sin(yaw))
        // +ny (xuống màn hình) -> -camForwardXZ = (sin(yaw), cos(yaw))
        return SIMD2<Float>(
            nx * c + ny * s,
            -nx * s + ny * c
        )
    }

    /// Chuyển vector joystick 2D sang mặt đất `XZ` nhưng giữ nguyên biên độ `[0.0 ... 1.0]` của cần điều khiển.
    func screenInputToWorldVector(_ screenVector: SIMD2<Float>) -> SIMD2<Float> {
        let lenSq = CollisionMath.lengthSquared(screenVector)
        guard lenSq > 1e-6 else { return .zero }
        let mag = min(1.0, sqrt(lenSq))
        return screenInputToWorldDirection(screenVector) * mag
    }

    // MARK: - Private Camera Basis Helpers

    private var cameraOrientationQuat: simd_quatf {
        let qYaw = simd_quatf(angle: yawRadians, axis: SIMD3<Float>(0, 1, 0))
        let qPitch = simd_quatf(angle: pitchRadians, axis: SIMD3<Float>(1, 0, 0))
        return simd_mul(qYaw, qPitch)
    }

    private var cameraForward3D: SIMD3<Float> {
        simd_act(cameraOrientationQuat, SIMD3<Float>(0, 0, -1))
    }

    private var cameraRight3D: SIMD3<Float> {
        simd_act(cameraOrientationQuat, SIMD3<Float>(1, 0, 0))
    }

    private var cameraUp3D: SIMD3<Float> {
        simd_act(cameraOrientationQuat, SIMD3<Float>(0, 1, 0))
    }

    private func applyTransform(
        to cameraNode: SCNNode,
        focusPos: SIMD3<Float>,
        shakeOffset: SIMD3<Float>
    ) {
        let orientation = cameraOrientationQuat
        let forward = simd_act(orientation, SIMD3<Float>(0, 0, -1))
        let camPos = focusPos - forward * focusDistanceMeters + shakeOffset

        cameraNode.simdOrientation = orientation
        cameraNode.simdPosition = camPos
    }
}
