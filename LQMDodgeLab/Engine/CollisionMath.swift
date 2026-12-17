import Foundation
import CoreGraphics
import simd

/// Bộ toán học va chạm thuần SIMD/Float (không dùng SKPhysicsWorld / Box2D),
/// loại bỏ hoàn toàn chi phí solver vật lý và hỗ trợ kiểm tra va chạm quét liên tục (chống xuyên đạn ở 30/45 FPS).
enum CollisionMath {
    @inline(__always)
    static func lengthSquared(_ v: SIMD2<Float>) -> Float {
        v.x * v.x + v.y * v.y
    }

    @inline(__always)
    static func distanceSquared(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
        lengthSquared(a - b)
    }

    @inline(__always)
    static func normalize(_ v: SIMD2<Float>) -> SIMD2<Float> {
        let lenSq = lengthSquared(v)
        guard lenSq > 1e-8 else { return SIMD2<Float>(1, 0) }
        return v / sqrt(lenSq)
    }

    /// Kiểm tra va chạm hình tròn - hình tròn.
    @inline(__always)
    static func circleIntersectsCircle(
        centerA: SIMD2<Float>,
        radiusA: Float,
        centerB: SIMD2<Float>,
        radiusB: Float
    ) -> Bool {
        let r = radiusA + radiusB
        return distanceSquared(centerA, centerB) <= r * r
    }

    /// Bình phương khoảng cách ngắn nhất từ điểm P tới đoạn thẳng AB.
    @inline(__always)
    static func distanceSquaredPointToSegment(
        point p: SIMD2<Float>,
        segA a: SIMD2<Float>,
        segB b: SIMD2<Float>
    ) -> Float {
        let ab = b - a
        let abLenSq = lengthSquared(ab)
        if abLenSq <= 1e-8 {
            return distanceSquared(p, a)
        }
        let ap = p - a
        let t = max(0, min(1, simd_dot(ap, ab) / abLenSq))
        let closest = a + ab * t
        return distanceSquared(p, closest)
    }

    /// Kiểm tra va chạm hình tròn với đoạn thẳng (dùng cho đạn bay nhanh như Elsu chống xuyên vật thể).
    @inline(__always)
    static func circleIntersectsSegment(
        center: SIMD2<Float>,
        radius: Float,
        segA: SIMD2<Float>,
        segB: SIMD2<Float>
    ) -> Bool {
        distanceSquaredPointToSegment(point: center, segA: segA, segB: segB) <= radius * radius
    }

    /// Kiểm tra va chạm hình tròn với hành lang chữ nhật xoay theo hướng `unitDir`.
    /// `origin` là điểm đầu trung tâm cạnh ngắn, `length` là chiều dài dọc `unitDir`, `halfWidth` là nửa bề rộng.
    @inline(__always)
    static func circleIntersectsOrientedCorridor(
        center: SIMD2<Float>,
        radius: Float,
        origin: SIMD2<Float>,
        unitDir: SIMD2<Float>,
        length: Float,
        halfWidth: Float
    ) -> Bool {
        let perp = SIMD2<Float>(-unitDir.y, unitDir.x)
        let rel = center - origin
        let along = simd_dot(rel, unitDir)
        let across = simd_dot(rel, perp)

        let clampedAlong = max(0, min(length, along))
        let clampedAcross = max(-halfWidth, min(halfWidth, across))

        let dx = along - clampedAlong
        let dy = across - clampedAcross
        return (dx * dx + dy * dy) <= radius * radius
    }

    /// Điểm trên đường cong Bézier bậc 2 (dùng cho 2 lưỡi cắt cong Cắt Không Gian của Yue).
    @inline(__always)
    static func quadraticBezier(
        p0: SIMD2<Float>,
        p1: SIMD2<Float>,
        p2: SIMD2<Float>,
        t: Float
    ) -> SIMD2<Float> {
        let u = 1.0 - t
        return (u * u) * p0 + (2.0 * u * t) * p1 + (t * t) * p2
    }

    /// Vector tiếp tuyến (chưa chuẩn hóa) trên đường cong Bézier bậc 2 để xoay hướng lưỡi cắt.
    @inline(__always)
    static func quadraticBezierTangent(
        p0: SIMD2<Float>,
        p1: SIMD2<Float>,
        p2: SIMD2<Float>,
        t: Float
    ) -> SIMD2<Float> {
        let u = 1.0 - t
        return (2.0 * u) * (p1 - p0) + (2.0 * t) * (p2 - p1)
    }

    @inline(__always)
    static func clampPoint(_ p: SIMD2<Float>, minX: Float, maxX: Float, minY: Float, maxY: Float) -> SIMD2<Float> {
        SIMD2<Float>(
            max(minX, min(maxX, p.x)),
            max(minY, min(maxY, p.y))
        )
    }

    @inline(__always)
    static func toCGPoint(_ v: SIMD2<Float>) -> CGPoint {
        CGPoint(x: CGFloat(v.x), y: CGFloat(v.y))
    }

    @inline(__always)
    static func toSIMD(_ p: CGPoint) -> SIMD2<Float> {
        SIMD2<Float>(Float(p.x), Float(p.y))
    }
}
