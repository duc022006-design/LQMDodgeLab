import Foundation
import SceneKit
import simd

// MARK: - Decoupled 1:1 Meter Cylindrical Collision Hitbox

/// Trụ va chạm vật lý (Cylindrical Hitbox) độc lập hoàn toàn với `SCNNode` và khung xương đồ họa 3D.
/// - Mọi phép kiểm tra trúng đòn chiêu thức đều tính thuần trên tọa độ `SIMD2<Float>` (mét),
///   đảm bảo model `.glb` bên ngoài dù có hiệu ứng nghiêng người / nhào lộn cũng không bao giờ làm sai lệch Hitbox.
struct MOBACylinderHitbox: Equatable {
    /// Tâm chân tướng trên mặt phẳng đất `XZ` (`y = 0.0`), đơn vị: mét.
    var centerXZ: SIMD2<Float>

    /// Bán kính trụ va chạm chuẩn MOBA (`0.48m`, nằm trong dải chuẩn `0.45m - 0.50m`).
    var radius: Float

    /// Chiều cao toàn thân chuẩn tướng MOBA (`1.80m`).
    var height: Float

    /// Cao độ đáy trụ (mặc định mặt đất `y = 0.0`).
    var baseY: Float

    init(
        centerXZ: SIMD2<Float> = .zero,
        radius: Float = 0.48,
        height: Float = MOBAMapConfig.heroHeight,
        baseY: Float = 0.0
    ) {
        self.centerXZ = centerXZ
        self.radius = max(0.05, radius)
        self.height = max(0.10, height)
        self.baseY = baseY
    }

    /// Cao độ đỉnh đầu của trụ va chạm (`baseY + height`, mặc định `1.80m`).
    @inline(__always)
    var topY: Float {
        baseY + height
    }

    /// Tọa độ 3D tại điểm đặt chân `(x, baseY, z)`.
    @inline(__always)
    var footPosition3D: SIMD3<Float> {
        SIMD3<Float>(centerXZ.x, baseY, centerXZ.y)
    }

    /// Tọa độ 3D tại tâm ngực tướng `(x, baseY + 0.5 * height, z)` (ví dụ `y = 0.90m`).
    @inline(__always)
    var chestCenter3D: SIMD3<Float> {
        SIMD3<Float>(centerXZ.x, baseY + height * 0.5, centerXZ.y)
    }

    // MARK: - Exact 1:1 Meter Intersection Helpers

    /// Kiểm tra giao cắt với vùng nổ hình tròn / đạn cầu trên mặt đất `XZ` (đơn vị: mét).
    @inline(__always)
    func intersectsCircle(center: SIMD2<Float>, radius otherRadius: Float) -> Bool {
        CollisionMath.circleIntersectsCircle(
            centerA: centerXZ,
            radiusA: radius,
            centerB: center,
            radiusB: max(0.0, otherRadius)
        )
    }

    /// Kiểm tra giao cắt quét liên tục (swept segment anti-tunneling) với đạn bay nhanh từ `segA` sang `segB` (đơn vị: mét).
    @inline(__always)
    func intersectsSegment(
        segA: SIMD2<Float>,
        segB: SIMD2<Float>,
        projectileRadius: Float = 0.0
    ) -> Bool {
        CollisionMath.circleIntersectsSegment(
            center: centerXZ,
            radius: radius + max(0.0, projectileRadius),
            segA: segA,
            segB: segB
        )
    }

    /// Overload thuận tiện dùng nhãn `from` / `to`.
    @inline(__always)
    func intersectsSegment(
        from segA: SIMD2<Float>,
        to segB: SIMD2<Float>,
        projectileRadius: Float = 0.0
    ) -> Bool {
        intersectsSegment(segA: segA, segB: segB, projectileRadius: projectileRadius)
    }

    /// Kiểm tra giao cắt với chiêu thức dạng hành lang chữ nhật xoay (tia Laser, sóng kiếm, đại địa chấn) theo đơn vị mét.
    @inline(__always)
    func intersectsCorridor(
        origin: SIMD2<Float>,
        direction: SIMD2<Float>,
        length: Float,
        halfWidth: Float
    ) -> Bool {
        let unitDir = CollisionMath.normalize(direction)
        return CollisionMath.circleIntersectsOrientedCorridor(
            center: centerXZ,
            radius: radius,
            origin: origin,
            unitDir: unitDir,
            length: max(0.0, length),
            halfWidth: max(0.0, halfWidth)
        )
    }

    /// Kiểm tra giao cắt 3D đầy đủ giữa 2 trụ Hitbox (cả mặt phẳng `XZ` và khoảng cao độ `Y`).
    @inline(__always)
    func intersectsCylinder(_ other: MOBACylinderHitbox) -> Bool {
        guard baseY <= other.topY && topY >= other.baseY else { return false }
        return intersectsCircle(center: other.centerXZ, radius: other.radius)
    }

    // MARK: - Near-Miss ("Né Sát Nút") Detection Helpers in Meters

    /// Kiểm tra người chơi vừa lách thoát sát mép vòng nổ hình tròn trong khoảng `marginMeters` (mặc định `0.36m`) mà không trúng đòn.
    @inline(__always)
    func isNearMissCircle(
        center: SIMD2<Float>,
        radius otherRadius: Float,
        marginMeters: Float = 0.36
    ) -> Bool {
        let rHit = radius + max(0.0, otherRadius)
        let rNear = rHit + max(0.05, marginMeters)
        let dSq = CollisionMath.distanceSquared(centerXZ, center)
        return dSq > (rHit * rHit) && dSq <= (rNear * rNear)
    }

    /// Kiểm tra người chơi vừa né sát đường đạn bay từ `segA` đến `segB` trong biên độ `marginMeters` (mặc định `0.36m`).
    @inline(__always)
    func isNearMissSegment(
        segA: SIMD2<Float>,
        segB: SIMD2<Float>,
        projectileRadius: Float,
        marginMeters: Float = 0.36
    ) -> Bool {
        let rHit = radius + max(0.0, projectileRadius)
        let rNear = rHit + max(0.05, marginMeters)
        let dSq = CollisionMath.distanceSquaredPointToSegment(point: centerXZ, segA: segA, segB: segB)
        return dSq > (rHit * rHit) && dSq <= (rNear * rNear)
    }

    /// Kiểm tra người chơi vừa né sát mép hành lang chiêu thức trong biên độ `marginMeters` (mặc định `0.36m`).
    @inline(__always)
    func isNearMissCorridor(
        origin: SIMD2<Float>,
        direction: SIMD2<Float>,
        length: Float,
        halfWidth: Float,
        marginMeters: Float = 0.36
    ) -> Bool {
        guard !intersectsCorridor(origin: origin, direction: direction, length: length, halfWidth: halfWidth) else {
            return false
        }
        let unitDir = CollisionMath.normalize(direction)
        return CollisionMath.circleIntersectsOrientedCorridor(
            center: centerXZ,
            radius: radius + max(0.05, marginMeters),
            origin: origin,
            unitDir: unitDir,
            length: max(0.0, length),
            halfWidth: max(0.0, halfWidth)
        )
    }
}

// MARK: - Skill Aim & Blink Result Value Types

/// Kết quả tính toán đường ngắm dự kiến trên mặt đất (tính sẵn va chạm tường/trụ theo mét).
struct MOBAAimPreviewResult: Equatable {
    let originXZ: SIMD2<Float>
    let destinationXZ: SIMD2<Float>
    let directionXZ: SIMD2<Float>
    let effectiveDistanceMeters: Float
}

/// Kết quả thực thi phép Tốc Biến (`Flicker`).
struct MOBAFlickerResult: Equatable {
    let didActivate: Bool
    let fromXZ: SIMD2<Float>
    let toXZ: SIMD2<Float>
    let directionXZ: SIMD2<Float>
}

// MARK: - Zero-Inertia MOBA Movement Controller (1:1 Meter Scale)

/// Bộ điều khiển di chuyển tướng MOBA phản hồi tức thì (Zero-Inertia / Zero-Drift) chuẩn Liên Quân Mobile:
/// - Tốc chạy cơ bản `5.35 m/s` (~380 MS) hoặc bật Giày `6.20 m/s` (~440 MS).
/// - Thả tay khỏi Joystick dừng vận tốc về `0` ngay trong cùng khung hình; đảo ngược 180° đổi vector vận tốc tức khắc không trượt quán tính.
/// - Tốc độ xoay hướng mặt cực nhanh (`turnRate >= 30.0 rad/s`, mặc định `36.0 rad/s`) theo góc ngắn nhất `[-π, +π]`.
/// - Hỗ trợ kỹ năng Lướt (`14.5 m/s` trong `0.22s` ≈ `3.19m`) và Tốc Biến (`3.80m`) có trượt/chặn tường mượt qua `MOBAMapConfig`.
final class MOBAMovementController {
    // MARK: - Standard MOBA Speed Constants (Meters / Second)

    /// Tốc chạy gốc chưa mua giày: `5.35 m/s` (tương đương ~380 Tốc chạy trong Liên Quân).
    static let baseMoveSpeedMetersPerSec: Float = 5.35

    /// Tốc chạy khi trang bị Giày (`bootsEnabled = true`): `6.20 m/s` (tương đương ~440 Tốc chạy trong Liên Quân).
    static let bootsMoveSpeedMetersPerSec: Float = 6.20

    /// Tốc độ xoay góc mặt tối thiểu theo chuẩn phản hồi MOBA (`>= 30.0 rad/s`).
    static let minimumTurnRateRadiansPerSec: Float = 30.0

    // MARK: - Configurable Gameplay Properties

    /// Tùy chọn mang Giày (+Tốc chạy lên `6.20 m/s`).
    var bootsEnabled: Bool = false

    /// Hệ số nhân tốc chạy bổ sung (mặc định `1.0`).
    var moveSpeedMultiplier: Float = 1.0

    /// Vận tốc góc xoay thân tướng (rad/giây, mặc định `36.0 rad/s` -> quay 180° chỉ mất ~0.087s).
    var turnRateRadiansPerSec: Float = 36.0 {
        didSet {
            turnRateRadiansPerSec = max(Self.minimumTurnRateRadiansPerSec, turnRateRadiansPerSec)
        }
    }

    /// Alias thuận tiện cho `turnRateRadiansPerSec` (`>= 30.0 rad/s`).
    var turnRate: Float {
        get { turnRateRadiansPerSec }
        set { turnRateRadiansPerSec = newValue }
    }

    /// Ngưỡng vùng chết (deadzone) của cần điều khiển để triệt tiêu nhiễu cảm ứng.
    var inputDeadzone: Float = 0.04

    // Thông số Lướt (Dash)
    var dashSpeedMetersPerSec: Float = 14.5
    var dashDurationSeconds: Float = 0.22
    var dashMaxCooldownSeconds: Float = 4.2

    // Thông số Tốc Biến (Flicker)
    var flickerDistanceMeters: Float = 3.8
    var flickerMaxCooldownSeconds: Float = 11.0

    // MARK: - Live Simulation State (Read-Only Externally)

    /// Trụ va chạm vật lý tách rời hoàn toàn khỏi `SCNNode` đồ họa.
    private(set) var hitbox: MOBACylinderHitbox

    /// Vị trí chân tướng trên mặt đất `XZ` (mét), luôn đồng bộ 1:1 với `hitbox.centerXZ`.
    private(set) var positionXZ: SIMD2<Float>

    /// Vector vận tốc tức thời trên mặt đất `XZ` (m/s) — bằng `.zero` ngay khoảnh khắc nhả nút di chuyển.
    private(set) var velocityXZ: SIMD2<Float> = .zero

    /// Vector hướng mặt mục tiêu trên mặt phẳng `XZ` (đơn vị).
    private(set) var facingDirectionXZ: SIMD2<Float>

    /// Góc xoay `eulerAngles.y` hiện tại (radian), hướng trục `+Z` cục bộ của model về phía `facingDirectionXZ`.
    private(set) var facingYawRadians: Float

    // Trạng thái kỹ năng Lướt & Tốc Biến
    private(set) var dashActiveRemaining: Float = 0.0
    private(set) var dashDirectionXZ: SIMD2<Float>
    private(set) var dashCooldownRemaining: Float = 0.0
    private(set) var flickerCooldownRemaining: Float = 0.0

    // MARK: - Computed Status Queries

    /// Tốc chạy mục tiêu hiện tại (m/s) dựa trên trạng thái Giày.
    var configuredMoveSpeedMetersPerSec: Float {
        let base = bootsEnabled ? Self.bootsMoveSpeedMetersPerSec : Self.baseMoveSpeedMetersPerSec
        return base * max(0.1, moveSpeedMultiplier)
    }

    /// Tốc độ dịch chuyển thực tế hiện tại (m/s).
    var currentSpeedMetersPerSec: Float {
        sqrt(CollisionMath.lengthSquared(velocityXZ))
    }

    /// Có đang trong hành trình kỹ năng Lướt hay không.
    var isDashing: Bool {
        dashActiveRemaining > 0.0
    }

    /// Tiến độ kỹ năng Lướt từ `0.0 -> 1.0` (hữu ích cho hoạt ảnh lộn nhào / nghiêng người).
    var dashProgress: Float {
        guard dashActiveRemaining > 0.0, dashDurationSeconds > 1e-4 else { return 0.0 }
        return max(0.0, min(1.0, 1.0 - (dashActiveRemaining / dashDurationSeconds)))
    }

    /// Có đang di chuyển (chạy bộ hoặc đang Lướt) hay không.
    var isMoving: Bool {
        isDashing || CollisionMath.lengthSquared(velocityXZ) > 1e-4
    }

    /// Tướng hiện có đang đứng ẩn trong 1 trong 4 bụi cỏ ven sông hay không.
    var isInsideRiverBrush: Bool {
        MOBAMapConfig.isInsideBrush(positionXZ, radius: hitbox.radius)
    }

    // MARK: - Init & Reset

    init(
        initialPositionXZ: SIMD2<Float> = .zero,
        initialFacingXZ: SIMD2<Float> = MOBAMapConfig.laneAxis,
        hitboxRadius: Float = MOBAMapConfig.defaultHeroHitboxRadius,
        heroHeight: Float = MOBAMapConfig.heroHeight,
        bootsEnabled: Bool = false
    ) {
        let normFacing = CollisionMath.normalize(initialFacingXZ)
        let validStart = MOBAMapConfig.resolveWalkablePosition(
            from: initialPositionXZ,
            to: initialPositionXZ,
            radius: hitboxRadius
        )

        self.positionXZ = validStart
        self.hitbox = MOBACylinderHitbox(
            centerXZ: validStart,
            radius: hitboxRadius,
            height: heroHeight,
            baseY: 0.0
        )
        self.facingDirectionXZ = normFacing
        self.facingYawRadians = MOBAMapConfig.facingYaw(for: normFacing)
        self.dashDirectionXZ = normFacing
        self.bootsEnabled = bootsEnabled
    }

    /// Đưa tướng về vị trí xuất phát, xóa toàn bộ vận tốc và thời gian hồi chiêu khi bắt đầu ván mới.
    func reset(
        positionXZ startXZ: SIMD2<Float> = .zero,
        facingXZ: SIMD2<Float> = MOBAMapConfig.laneAxis
    ) {
        let normFacing = CollisionMath.normalize(facingXZ)
        let resolvedPos = MOBAMapConfig.resolveWalkablePosition(
            from: startXZ,
            to: startXZ,
            radius: hitbox.radius
        )
        self.positionXZ = resolvedPos
        self.hitbox.centerXZ = resolvedPos
        self.velocityXZ = .zero
        self.facingDirectionXZ = normFacing
        self.facingYawRadians = MOBAMapConfig.facingYaw(for: normFacing)
        self.dashDirectionXZ = normFacing
        self.dashActiveRemaining = 0.0
        self.dashCooldownRemaining = 0.0
        self.flickerCooldownRemaining = 0.0
    }

    // MARK: - Per-Frame Zero-Inertia Simulation Update

    /// Cập nhật di chuyển, hồi chiêu và góc xoay tướng trong 1 khung hình với vector hướng thế giới `worldMoveDirection` (`XZ`).
    func update(dt rawDT: Float, worldMoveDirection: SIMD2<Float>) {
        let dt = max(0.0, min(rawDT, 1.0 / 15.0))
        guard dt > 0.0 else { return }

        // 1. Giảm đồng hồ hồi chiêu
        if dashCooldownRemaining > 0.0 {
            dashCooldownRemaining = max(0.0, dashCooldownRemaining - dt)
        }
        if flickerCooldownRemaining > 0.0 {
            flickerCooldownRemaining = max(0.0, flickerCooldownRemaining - dt)
        }

        // 2. Xử lý hành trình Lướt (Dash) hoặc chạy bộ Zero-Inertia
        if dashActiveRemaining > 0.0 {
            let dashDT = min(dt, dashActiveRemaining)
            dashActiveRemaining = max(0.0, dashActiveRemaining - dt)

            let commandedVel = dashDirectionXZ * dashSpeedMetersPerSec
            let targetPos = positionXZ + commandedVel * dashDT
            positionXZ = MOBAMapConfig.resolveWalkablePosition(
                from: positionXZ,
                to: targetPos,
                radius: hitbox.radius
            )
            hitbox.centerXZ = positionXZ
            facingDirectionXZ = dashDirectionXZ
            facingYawRadians = MOBAMapConfig.facingYaw(for: dashDirectionXZ)

            // Nếu Lướt vừa kết thúc giữa khung hình, áp dụng ngay trạng thái input hiện tại (dừng ngay nếu thả tay!)
            let leftoverDT = dt - dashDT
            if dashActiveRemaining <= 0.0 {
                if leftoverDT > 1e-5 {
                    applyInstantGroundMovement(dt: leftoverDT, worldMoveDirection: worldMoveDirection)
                } else {
                    let deadzoneSq = inputDeadzone * inputDeadzone
                    if CollisionMath.lengthSquared(worldMoveDirection) <= deadzoneSq {
                        velocityXZ = .zero
                    } else {
                        velocityXZ = CollisionMath.normalize(worldMoveDirection) * configuredMoveSpeedMetersPerSec
                    }
                }
            } else {
                velocityXZ = commandedVel
            }
        } else {
            applyInstantGroundMovement(dt: dt, worldMoveDirection: worldMoveDirection)
        }
    }

    /// Overload tiện lợi: nhận trực tiếp vector cảm ứng 2D trên màn hình `(dx, dy)` và chuyển qua `MOBACameraRig` trước khi cập nhật.
    func update(dt: Float, screenInput: SIMD2<Float>, cameraRig: MOBACameraRig) {
        let worldDir = cameraRig.screenInputToWorldDirection(screenInput)
        update(dt: dt, worldMoveDirection: worldDir)
    }

    private func applyInstantGroundMovement(dt: Float, worldMoveDirection: SIMD2<Float>) {
        let deadzoneSq = inputDeadzone * inputDeadzone
        let inputLenSq = CollisionMath.lengthSquared(worldMoveDirection)

        if inputLenSq <= deadzoneSq {
            // ZERO INERTIA / ZERO DRIFT: nhả ngón cái dừng vận tốc về đúng 0 ngay lập tức trong khung hình này!
            velocityXZ = .zero
        } else {
            // Đổi hướng tức thì (kể cả quay gắt 180°) không bị trễ đà quán tính của frame trước
            let moveDir = worldMoveDirection / sqrt(inputLenSq)
            let speed = configuredMoveSpeedMetersPerSec
            velocityXZ = moveDir * speed
            facingDirectionXZ = moveDir

            let desiredPos = positionXZ + velocityXZ * dt
            positionXZ = MOBAMapConfig.resolveWalkablePosition(
                from: positionXZ,
                to: desiredPos,
                radius: hitbox.radius
            )
            hitbox.centerXZ = positionXZ
        }

        // Xoay nhanh góc mặt `facingYawRadians` theo cung ngắn nhất (>= 30 rad/s)
        let targetYaw = MOBAMapConfig.facingYaw(for: facingDirectionXZ)
        facingYawRadians = Self.stepYawShortestArc(
            current: facingYawRadians,
            target: targetYaw,
            maxDelta: turnRateRadiansPerSec * dt
        )
    }

    // MARK: - Directional Dash (Lướt) & Instant Flicker (Tốc Biến)

    /// Kích hoạt kỹ năng Lướt (`14.5 m/s` trong `0.22s` ≈ `3.2m`).
    /// Nếu `worldDirection` bằng `.zero` hoặc `nil` (chạm nhanh nút Lướt), tự động lướt theo hướng mặt `facingDirectionXZ` hiện tại.
    @discardableResult
    func triggerDash(worldDirection: SIMD2<Float>? = nil, ignoreCooldown: Bool = false) -> Bool {
        guard !isDashing else { return false }
        guard ignoreCooldown || dashCooldownRemaining <= 0.0 else { return false }

        let dir = resolveSkillDirection(worldDirection)
        dashDirectionXZ = dir
        facingDirectionXZ = dir
        facingYawRadians = MOBAMapConfig.facingYaw(for: dir)
        dashActiveRemaining = dashDurationSeconds
        dashCooldownRemaining = dashMaxCooldownSeconds
        velocityXZ = dir * dashSpeedMetersPerSec
        return true
    }

    /// Kích hoạt phép bổ trợ Tốc Biến (`3.8m` dịch chuyển tức thời), kẹp/giải va chạm qua `MOBAMapConfig`.
    /// Nếu `worldDirection` bằng `.zero` hoặc `nil` (chạm nhanh), tự động Tốc Biến theo hướng mặt hiện tại.
    @discardableResult
    func triggerFlicker(worldDirection: SIMD2<Float>? = nil, ignoreCooldown: Bool = false) -> MOBAFlickerResult {
        let origin = positionXZ
        guard ignoreCooldown || flickerCooldownRemaining <= 0.0 else {
            return MOBAFlickerResult(
                didActivate: false,
                fromXZ: origin,
                toXZ: origin,
                directionXZ: facingDirectionXZ
            )
        }

        let dir = resolveSkillDirection(worldDirection)
        let rawTarget = origin + dir * flickerDistanceMeters
        let resolvedDest = MOBAMapConfig.resolveBlinkDestination(
            from: origin,
            target: rawTarget,
            radius: hitbox.radius
        )

        // Hủy đà Lướt dở dang (nếu người chơi combo Lướt + Tốc Biến) và đặt vị trí mới ngay tức khắc
        dashActiveRemaining = 0.0
        positionXZ = resolvedDest
        hitbox.centerXZ = resolvedDest
        facingDirectionXZ = dir
        facingYawRadians = MOBAMapConfig.facingYaw(for: dir)
        flickerCooldownRemaining = flickerMaxCooldownSeconds

        return MOBAFlickerResult(
            didActivate: true,
            fromXZ: origin,
            toXZ: resolvedDest,
            directionXZ: dir
        )
    }

    /// Tính điểm đáp thực tế trên mặt đất (đã kẹp tường/trụ) để hiển thị mũi tên & vòng đáp ngắm trước cho Lướt / Tốc Biến.
    func previewSkillDestination(
        isFlicker: Bool,
        worldDirection: SIMD2<Float>? = nil
    ) -> MOBAAimPreviewResult {
        let dir = resolveSkillDirection(worldDirection)
        let range = isFlicker ? flickerDistanceMeters : (dashSpeedMetersPerSec * dashDurationSeconds)
        let rawTarget = positionXZ + dir * range
        let dest = isFlicker
            ? MOBAMapConfig.resolveBlinkDestination(from: positionXZ, target: rawTarget, radius: hitbox.radius)
            : MOBAMapConfig.resolveWalkablePosition(from: positionXZ, to: rawTarget, radius: hitbox.radius)

        let delta = dest - positionXZ
        return MOBAAimPreviewResult(
            originXZ: positionXZ,
            destinationXZ: dest,
            directionXZ: dir,
            effectiveDistanceMeters: sqrt(CollisionMath.lengthSquared(delta))
        )
    }

    // MARK: - Optional Visual Node Sync Helper (One-Way: Simulation -> Visual Only)

    /// Đồng bộ một chiều tọa độ mặt đất `(x, 0, z)` và góc quay `eulerAngles.y` sang `SCNNode` hiển thị
    /// (Hitbox vật lý tuyệt đối không đọc ngược từ `SCNNode`).
    func syncVisualNode(_ rootNode: SCNNode, yawPivotNode: SCNNode? = nil) {
        rootNode.position = SCNVector3(positionXZ.x, 0.0, positionXZ.y)
        let targetPivot = yawPivotNode ?? rootNode
        targetPivot.eulerAngles.y = facingYawRadians
    }

    // MARK: - Angle & Direction Utilities

    @inline(__always)
    private func resolveSkillDirection(_ candidate: SIMD2<Float>?) -> SIMD2<Float> {
        if let dir = candidate, CollisionMath.lengthSquared(dir) > 1e-4 {
            return CollisionMath.normalize(dir)
        }
        return facingDirectionXZ
    }

    /// Độ lệch góc ngắn nhất từ `current` sang `target` trong miền `[-π, +π]`.
    @inline(__always)
    static func shortestAngleDelta(from current: Float, to target: Float) -> Float {
        var diff = (target - current).truncatingRemainder(dividingBy: .pi * 2.0)
        if diff > .pi { diff -= .pi * 2.0 }
        if diff < -.pi { diff += .pi * 2.0 }
        return diff
    }

    /// Đưa góc bất kỳ về miền chuẩn `[-π, +π]`.
    @inline(__always)
    static func wrapAnglePi(_ angle: Float) -> Float {
        var wrapped = angle.truncatingRemainder(dividingBy: .pi * 2.0)
        if wrapped > .pi { wrapped -= .pi * 2.0 }
        if wrapped < -.pi { wrapped += .pi * 2.0 }
        return wrapped
    }

    @inline(__always)
    private static func stepYawShortestArc(current: Float, target: Float, maxDelta: Float) -> Float {
        let delta = shortestAngleDelta(from: current, to: target)
        if abs(delta) <= maxDelta {
            return wrapAnglePi(target)
        }
        return wrapAnglePi(current + (delta >= 0.0 ? maxDelta : -maxDelta))
    }
}
