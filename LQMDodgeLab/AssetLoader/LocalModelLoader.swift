import Foundation
import SceneKit
import UIKit
import simd

// MARK: - Asset Source, Step & Progress Metadata

/// Nguồn gốc của mô hình 3D đang sử dụng trong đấu trường.
enum ModelSourceKind: Equatable, Sendable {
    /// Nạp từ thư mục Documents/assets/models/ trên iPhone (Files / Finder / iTunes File Sharing).
    case documentsLocal(filename: String)
    /// Nạp từ App Bundle (Resources/assets/models/).
    case bundleLocal(filename: String)
    /// Phát hiện file .fbx (iOS không có Autodesk FBX SDK runtime) -> thông báo rõ và chuyển sang model tích hợp.
    case fbxUnsupportedFallback(filename: String)
    /// Không có file ngoài -> dùng mô hình 3D stylized low-poly tích hợp sẵn (chuẩn 1.80m).
    case proceduralFallback

    var isCustomLocalModel: Bool {
        switch self {
        case .documentsLocal, .bundleLocal:
            return true
        case .fbxUnsupportedFallback, .proceduralFallback:
            return false
        }
    }

    /// Nhãn hiển thị ngắn gọn trên giao diện OLED Loading / Cài đặt.
    var badgeTitle: String {
        switch self {
        case .documentsLocal(let filename):
            return "Đã nạp model local (\(filename))"
        case .bundleLocal(let filename):
            return "Đã nạp model local (\(filename))"
        case .fbxUnsupportedFallback:
            return "Dùng model 3D tích hợp (1.8m) · Hãy đổi FBX -> GLB"
        case .proceduralFallback:
            return "Dùng model 3D tích hợp (1.8m)"
        }
    }

    var shortBadgeTitle: String {
        isCustomLocalModel ? "Đã nạp model local" : "Dùng model 3D tích hợp (1.8m)"
    }

    var detailSubtitle: String? {
        switch self {
        case .documentsLocal(let filename):
            return "Documents/assets/models/\(filename)"
        case .bundleLocal(let filename):
            return "Bundle/assets/models/\(filename)"
        case .fbxUnsupportedFallback(let filename):
            return "Phát hiện \(filename) (hãy đổi sang .glb / .usdz)"
        case .proceduralFallback:
            return nil
        }
    }
}

/// Vai trò của từng gói tài nguyên 3D cần kiểm tra khi vào trận.
enum ModelAssetSlot: String, CaseIterable, Identifiable, Sendable {
    case hero = "hero.glb"
    case enemy = "enemy.glb"
    case map = "map.glb"

    var id: String { rawValue }

    var baseStem: String {
        switch self {
        case .hero: return "hero"
        case .enemy: return "enemy"
        case .map: return "map"
        }
    }

    var displayLabel: String {
        switch self {
        case .hero: return "Tướng người chơi (hero.glb)"
        case .enemy: return "Tướng địch tung chiêu (enemy.glb)"
        case .map: return "Đấu trường Đường Giữa (map.glb)"
        }
    }
}

/// Trạng thái từng bước nạp tài nguyên hiển thị trên `ModelLoadingOverlayView`.
struct ModelAssetStepReport: Identifiable, Equatable, Sendable {
    enum StepPhase: Equatable, Sendable {
        case waiting
        case scanning
        case parsing(filename: String)
        case completed(ModelSourceKind)
    }

    let slot: ModelAssetSlot
    var phase: StepPhase

    var id: String { slot.id }
}

/// Bản chụp tiến trình nạp bất đồng bộ (0.0 -> 1.0) gửi về UI.
struct ModelLoadingSnapshot: Equatable, Sendable {
    var progress: Double
    var currentSlot: ModelAssetSlot
    var statusMessage: String
    var steps: [ModelAssetStepReport]
    var diagnostics: [String]
    var isFinished: Bool

    static var initial: ModelLoadingSnapshot {
        ModelLoadingSnapshot(
            progress: 0.0,
            currentSlot: .hero,
            statusMessage: "Đang quét thư mục assets/models/...",
            steps: ModelAssetSlot.allCases.map { ModelAssetStepReport(slot: $0, phase: .waiting) },
            diagnostics: [],
            isFinished: false
        )
    }
}

/// Kết quả đo đạc & chuẩn hóa kích thước 1:1 mét cho nhân vật 3D.
struct CharacterNormalizationResult: Equatable, Sendable {
    let rawBoundsMin: SIMD3<Float>
    let rawBoundsMax: SIMD3<Float>
    let rawHeightMeters: Float
    let appliedUniformScale: Float
    let normalizedHeightMeters: Float
    let appliedTranslationOffset: SIMD3<Float>
}

// MARK: - Animation Types & CharacterAnimationController

/// Các trạng thái hoạt ảnh chuẩn MOBA 1:1 mét.
enum CharacterAnimationState: Equatable {
    case idle
    case run(speedMetersPerSec: Float)
    case hit
    case dash
}

/// Kênh hoạt ảnh biến đổi node trích xuất từ file `.glb` (`CAAnimation`) hoặc `.usdz`/`.scn`/`.dae` (`SCNAnimation`).
struct ExtractedNodeChannelAnimation {
    enum Payload {
        case ca(CAAnimation)
        case scn(SCNAnimation)
    }

    /// Tên định danh node đích trong cây `SCNNode` (ví dụ `"__gltf_n3"`).
    let targetNodeName: String
    /// Khóa định danh kênh (ví dụ `"position"`, `"orientation"`, `"scale"`).
    let channelKey: String
    let payload: Payload

    init(targetNodeName: String, channelKey: String, animation: CAAnimation) {
        self.targetNodeName = targetNodeName
        self.channelKey = channelKey
        self.payload = .ca(animation)
    }

    init(targetNodeName: String, channelKey: String, scnAnimation: SCNAnimation) {
        self.targetNodeName = targetNodeName
        self.channelKey = channelKey
        self.payload = .scn(scnAnimation)
    }
}

/// Một clip hoạt ảnh hoàn chỉnh (gồm nhiều kênh xương/node chạy đồng bộ).
struct ExtractedAnimationClip {
    let name: String
    let duration: TimeInterval
    let channels: [ExtractedNodeChannelAnimation]
}

/// Bộ điều khiển hoạt ảnh nhân vật 3D:
/// - Nếu model `.glb`/`.usdz` có sẵn clip `idle`/`run`/`walk`/`hit`/`dash`, tự động chạy `SCNAnimationPlayer`
///   với thời gian pha trộn mượt `0.14s` và co giãn tốc độ chạy tỷ lệ thuận `speedMetersPerSec / 5.35`.
/// - Nếu model tĩnh hoặc dùng model 3D stylized low-poly tích hợp (`1.80m`), tự động nội suy chuyển động
///   khớp chân/tay/áo choàng + nhún bước chạy / nghiêng thân / giật lùi khi trúng đòn cực mượt, không bao giờ lỗi.
final class CharacterAnimationController {
    /// Tốc độ chạy cơ bản chuẩn Liên Quân (380 MS ~ 5.35 m/s).
    static let referenceRunSpeed: Float = 5.35
    /// Thời gian chuyển pha mượt giữa các trạng thái (giây).
    static let blendDuration: Float = 0.14

    private weak var motionPivot: SCNNode?
    private weak var modelRoot: SCNNode?

    // Các khớp procedural (tự động tìm thấy trên model 3D tích hợp hoặc rig có đặt tên tương ứng)
    private weak var procTorso: SCNNode?
    private weak var procHead: SCNNode?
    private weak var procLegL: SCNNode?
    private weak var procLegR: SCNNode?
    private weak var procArmL: SCNNode?
    private weak var procArmR: SCNNode?
    private weak var procCape: SCNNode?

    // Hình thái gốc của các khớp procedural để cộng bù góc xoay an toàn
    private var baseTorsoEuler = SIMD3<Float>.zero
    private var baseHeadEuler = SIMD3<Float>.zero
    private var baseLegLEuler = SIMD3<Float>.zero
    private var baseLegREuler = SIMD3<Float>.zero
    private var baseArmLEuler = SIMD3<Float>.zero
    private var baseArmREuler = SIMD3<Float>.zero
    private var baseCapeEuler = SIMD3<Float>.zero

    // Các clip hoạt ảnh nhúng trong file 3D (nếu có)
    private enum ClipRole: String, CaseIterable {
        case idle
        case run
        case hit
        case dash
    }

    private var activeClipRole: ClipRole?
    private var playersByRole: [ClipRole: [SCNAnimationPlayer]] = [:]

    // Trạng thái & trọng số pha trộn 4 chiều (tổng = 1.0)
    private(set) var currentState: CharacterAnimationState = .idle
    private var wIdle: Float = 1.0
    private var wRun: Float = 0.0
    private var wHit: Float = 0.0
    private var wDash: Float = 0.0

    private var idlePhase: Float = 0.0
    private var runPhase: Float = 0.0
    private var hitPhase: Float = 0.0
    private var hitOverrideTimer: Float = 0.0
    private var latestRunSpeed: Float = CharacterAnimationController.referenceRunSpeed

    init(motionPivot: SCNNode, modelRoot: SCNNode, clips: [ExtractedAnimationClip]) {
        self.motionPivot = motionPivot
        self.modelRoot = modelRoot
        bindProceduralJoints(in: modelRoot)
        bindEmbeddedClips(clips, onto: modelRoot)
        activateEmbeddedRoleIfNeeded(for: .idle)
    }

    /// Kích hoạt phản ứng giật lùi khi trúng chiêu trong `duration` giây rồi tự pha trộn về trạng thái di chuyển.
    func triggerHitReaction(duration: Float = 0.22) {
        hitOverrideTimer = max(hitOverrideTimer, max(0.08, duration))
        hitPhase = 0.0
        transitionEmbeddedClipIfNeeded(to: .hit)
    }

    /// Cập nhật hoạt ảnh mỗi khung hình (`dt` tính bằng giây).
    func update(dt: Float, state: CharacterAnimationState) {
        let clampedDt = min(max(dt, 0.0), 0.1)

        if hitOverrideTimer > 0 {
            hitOverrideTimer = max(0.0, hitOverrideTimer - clampedDt)
        }

        let effectiveState: CharacterAnimationState
        if case .hit = state {
            effectiveState = .hit
        } else if hitOverrideTimer > 0 {
            effectiveState = .hit
            // Vẫn ghi nhớ vận tốc chạy nền để ngay khi hết choáng sẽ bắt nhịp chạy tức thì
            if case .run(let spd) = state {
                latestRunSpeed = max(0.1, spd)
            }
        } else {
            effectiveState = state
        }

        if currentState != effectiveState {
            if case .hit = effectiveState, currentState != .hit {
                hitPhase = 0.0
            }
            currentState = effectiveState
            transitionEmbeddedClipIfNeeded(to: effectiveState)
        }

        if case .run(let spd) = effectiveState {
            latestRunSpeed = max(0.1, spd)
        }

        // 1. Pha trộn mượt trọng số trạng thái trong 0.14 giây
        let targetIdle: Float
        let targetRun: Float
        let targetHit: Float
        let targetDash: Float

        switch effectiveState {
        case .idle:
            targetIdle = 1; targetRun = 0; targetHit = 0; targetDash = 0
        case .run:
            targetIdle = 0; targetRun = 1; targetHit = 0; targetDash = 0
        case .hit:
            targetIdle = 0; targetRun = 0; targetHit = 1; targetDash = 0
        case .dash:
            targetIdle = 0; targetRun = 0; targetHit = 0; targetDash = 1
        }

        let alpha = min(1.0, clampedDt / max(0.02, Self.blendDuration))
        wIdle += (targetIdle - wIdle) * alpha
        wRun  += (targetRun  - wRun)  * alpha
        wHit  += (targetHit  - wHit)  * alpha
        wDash += (targetDash - wDash) * alpha

        let weightSum = wIdle + wRun + wHit + wDash
        if weightSum > 1e-5 {
            let inv = 1.0 / weightSum
            wIdle *= inv
            wRun  *= inv
            wHit  *= inv
            wDash *= inv
        } else {
            wIdle = 1.0; wRun = 0; wHit = 0; wDash = 0
        }

        // 2. Cập nhật tốc độ phát clip nhúng cho trạng thái chạy
        let speedRatio = max(0.25, min(3.2, latestRunSpeed / Self.referenceRunSpeed))
        if activeClipRole == .run, let runPlayers = playersByRole[.run] {
            let desiredSpeed = CGFloat(speedRatio)
            for player in runPlayers where abs(player.speed - desiredSpeed) > 0.01 {
                player.speed = desiredSpeed
            }
        }

        // 3. Tiến pha thời gian cho chuyển động procedural
        idlePhase += clampedDt * 2.4
        if idlePhase > Float.pi * 200 { idlePhase -= Float.pi * 200 }

        runPhase += clampedDt * (10.8 * speedRatio)
        if runPhase > Float.pi * 200 { runPhase -= Float.pi * 200 }

        hitPhase = min(1.0, hitPhase + clampedDt * 5.2)

        applyProceduralMotion(speedRatio: speedRatio)
    }

    // MARK: - Private Procedural & Embedded Helpers

    private func applyProceduralMotion(speedRatio: Float) {
        guard let pivot = motionPivot else { return }

        let hasEmbeddedIdle = playersByRole[.idle] != nil
        let hasEmbeddedRun  = playersByRole[.run] != nil
        let hasEmbeddedHit  = playersByRole[.hit] != nil
        let hasEmbeddedDash = playersByRole[.dash] != nil

        // Chỉ áp dụng root motion cho những trạng thái chưa có clip nhúng tương ứng,
        // tránh cộng chồng gấp đôi độ nhún chân lên clip xương có sẵn.
        let procIdleW = hasEmbeddedIdle ? 0.0 : wIdle
        let procRunW  = hasEmbeddedRun  ? 0.0 : wRun
        let procHitW  = hasEmbeddedHit  ? 0.0 : wHit
        let procDashW = hasEmbeddedDash ? 0.0 : wDash

        // Nhịp thở nhẹ tại chỗ (luôn >= 0 để chân không lún xuống dưới mặt đất y = 0)
        let idleBreath = (sin(idlePhase) * 0.5 + 0.5) * 0.018 * procIdleW
        // Độ nảy sải bước chạy theo vận tốc thực tế (>= 0, chạm đúng y = 0 ở mỗi nhịp đáp chân)
        let strideBounce = abs(sin(runPhase)) * min(0.075, 0.052 * sqrt(speedRatio)) * procRunW
        // Độ rướn lướt thấp người về phía trước (+Z)
        let dashHover: Float = 0.035 * procDashW

        let yOffset = idleBreath + strideBounce + dashHover

        // Góc nghiêng thân trước/sau (+X pitch trong hệ trục +Z hướng mặt trước:
        // xoay dương quanh trục +X sẽ gập đỉnh đầu về hướng +Z tức là nghiêng người lao tới trước!)
        let runForwardLean: Float = min(0.24, 0.15 * speedRatio) * procRunW
        let dashForwardLean: Float = 0.36 * procDashW
        // Giật ngửa ra sau (-X pitch) kèm lùi nhẹ (-Z) khi trúng chiêu
        let hitEnvelope = sin(hitPhase * Float.pi)
        let hitBackFlinch: Float = -0.28 * hitEnvelope * procHitW
        let hitRecoilZ: Float = -0.09 * hitEnvelope * procHitW

        let sideSwayAngle: Float = sin(runPhase) * 0.045 * procRunW

        pivot.simdPosition = SIMD3<Float>(0, yOffset, hitRecoilZ)
        pivot.eulerAngles = SCNVector3(
            runForwardLean + dashForwardLean + hitBackFlinch,
            sin(runPhase) * 0.06 * procRunW,
            sideSwayAngle
        )

        // Nếu nhân vật có các khớp tay/chân/áo choàng (như mô hình 3D stylized tích hợp 1.80m),
        // diễn hoạt sải chân, đánh tay đối xứng và tung bay áo choàng cực kỳ sống động!
        let limbStride = sin(runPhase) * min(0.82, 0.62 * speedRatio) * procRunW
        let idleArmSway = sin(idlePhase * 0.9) * 0.05 * procIdleW

        if let legL = procLegL {
            let pitch = baseLegLEuler.x - limbStride + (0.32 * procDashW) + (0.14 * hitEnvelope * procHitW)
            legL.eulerAngles = SCNVector3(pitch, baseLegLEuler.y, baseLegLEuler.z)
        }
        if let legR = procLegR {
            let pitch = baseLegREuler.x + limbStride - (0.24 * procDashW) - (0.10 * hitEnvelope * procHitW)
            legR.eulerAngles = SCNVector3(pitch, baseLegREuler.y, baseLegREuler.z)
        }
        if let armL = procArmL {
            let pitch = baseArmLEuler.x + limbStride * 0.78 + idleArmSway - (0.55 * procDashW) - (0.35 * hitEnvelope * procHitW)
            armL.eulerAngles = SCNVector3(pitch, baseArmLEuler.y, baseArmLEuler.z - 0.05 * procIdleW)
        }
        if let armR = procArmR {
            let pitch = baseArmREuler.x - limbStride * 0.78 - idleArmSway - (0.55 * procDashW) - (0.35 * hitEnvelope * procHitW)
            armR.eulerAngles = SCNVector3(pitch, baseArmREuler.y, baseArmREuler.z + 0.05 * procIdleW)
        }
        if let torso = procTorso {
            let twistY = baseTorsoEuler.y - sin(runPhase) * 0.12 * procRunW
            let breathX = baseTorsoEuler.x + sin(idlePhase) * 0.025 * procIdleW
            torso.eulerAngles = SCNVector3(breathX, twistY, baseTorsoEuler.z)
        }
        if let head = procHead {
            // Đầu giữ thăng bằng nhẹ ngược chiều gập thân để mắt luôn nhìn thẳng mục tiêu
            let counterPitch = baseHeadEuler.x - (runForwardLean * 0.35) - (dashForwardLean * 0.40)
            head.eulerAngles = SCNVector3(counterPitch, baseHeadEuler.y, baseHeadEuler.z)
        }
        if let cape = procCape {
            // Áo choàng phía sau (-Z) tung lên khi chạy / lướt
            let billow = baseCapeEuler.x
                + (0.06 + sin(idlePhase * 1.3) * 0.04) * procIdleW
                + (0.36 + abs(cos(runPhase)) * 0.14) * procRunW
                + 0.68 * procDashW
            cape.eulerAngles = SCNVector3(billow, baseCapeEuler.y, baseCapeEuler.z)
        }
    }

    private func bindProceduralJoints(in root: SCNNode) {
        procTorso = root.childNode(withName: "__proc_torso", recursively: true)
        procHead  = root.childNode(withName: "__proc_head", recursively: true)
        procLegL  = root.childNode(withName: "__proc_leg_l", recursively: true)
        procLegR  = root.childNode(withName: "__proc_leg_r", recursively: true)
        procArmL  = root.childNode(withName: "__proc_arm_l", recursively: true)
        procArmR  = root.childNode(withName: "__proc_arm_r", recursively: true)
        procCape  = root.childNode(withName: "__proc_cape", recursively: true)

        if let n = procTorso { baseTorsoEuler = SIMD3(n.eulerAngles.x, n.eulerAngles.y, n.eulerAngles.z) }
        if let n = procHead  { baseHeadEuler  = SIMD3(n.eulerAngles.x, n.eulerAngles.y, n.eulerAngles.z) }
        if let n = procLegL  { baseLegLEuler  = SIMD3(n.eulerAngles.x, n.eulerAngles.y, n.eulerAngles.z) }
        if let n = procLegR  { baseLegREuler  = SIMD3(n.eulerAngles.x, n.eulerAngles.y, n.eulerAngles.z) }
        if let n = procArmL  { baseArmLEuler  = SIMD3(n.eulerAngles.x, n.eulerAngles.y, n.eulerAngles.z) }
        if let n = procArmR  { baseArmREuler  = SIMD3(n.eulerAngles.x, n.eulerAngles.y, n.eulerAngles.z) }
        if let n = procCape  { baseCapeEuler  = SIMD3(n.eulerAngles.x, n.eulerAngles.y, n.eulerAngles.z) }
    }

    private func bindEmbeddedClips(_ clips: [ExtractedAnimationClip], onto root: SCNNode) {
        guard !clips.isEmpty else { return }

        func matchClip(keywords: [String]) -> ExtractedAnimationClip? {
            for kw in keywords {
                if let hit = clips.first(where: { $0.name.localizedCaseInsensitiveContains(kw) }) {
                    return hit
                }
            }
            return nil
        }

        var chosen: [ClipRole: ExtractedAnimationClip] = [:]
        if let c = matchClip(keywords: ["idle", "stand", "wait", "breath", "rest"]) {
            chosen[.idle] = c
        }
        if let c = matchClip(keywords: ["run", "sprint", "jog", "walk", "move", "locomot"]) {
            chosen[.run] = c
        }
        if let c = matchClip(keywords: ["hit", "hurt", "damage", "flinch", "impact", "react"]) {
            chosen[.hit] = c
        }
        if let c = matchClip(keywords: ["dash", "dodge", "roll", "slide"]) {
            chosen[.dash] = c
        } else if let runClip = chosen[.run] {
            chosen[.dash] = runClip
        }

        // Nếu file .glb chỉ có đúng 1 clip không đặt tên rõ, gán cho trạng thái chạy/idle mặc định
        if chosen.isEmpty, let first = clips.first {
            chosen[.idle] = first
            chosen[.run] = first
        }

        for (role, clip) in chosen {
            var rolePlayers: [SCNAnimationPlayer] = []
            let isLooping = (role == .idle || role == .run || role == .dash)

            for ch in clip.channels {
                let targetNode: SCNNode?
                if ch.targetNodeName == "__root__" {
                    targetNode = root
                } else {
                    targetNode = root.childNode(withName: ch.targetNodeName, recursively: true)
                }
                guard let node = targetNode else { continue }

                let scnAnim: SCNAnimation
                switch ch.payload {
                case .ca(let templateCA):
                    guard let copiedCA = templateCA.copy() as? CAAnimation else { continue }
                    copiedCA.repeatCount = isLooping ? .greatestFiniteMagnitude : 1
                    copiedCA.isRemovedOnCompletion = false
                    copiedCA.usesSceneTimeBase = false
                    scnAnim = SCNAnimation(caAnimation: copiedCA)
                case .scn(let templateSCN):
                    let copiedSCN = (templateSCN.copy() as? SCNAnimation) ?? templateSCN
                    copiedSCN.repeatCount = isLooping ? .greatestFiniteMagnitude : 1
                    copiedSCN.isRemovedOnCompletion = false
                    copiedSCN.usesSceneTimeBase = false
                    scnAnim = copiedSCN
                }

                scnAnim.blendInDuration = TimeInterval(Self.blendDuration)
                scnAnim.blendOutDuration = TimeInterval(Self.blendDuration)

                let player = SCNAnimationPlayer(animation: scnAnim)
                player.stop()
                let playerKey = "lqm_\(role.rawValue)_\(ch.channelKey)"
                node.addAnimationPlayer(player, forKey: playerKey)
                rolePlayers.append(player)
            }

            if !rolePlayers.isEmpty {
                playersByRole[role] = rolePlayers
            }
        }
    }

    private func roleForState(_ state: CharacterAnimationState) -> ClipRole {
        switch state {
        case .idle: return .idle
        case .run:  return .run
        case .hit:  return .hit
        case .dash: return .dash
        }
    }

    private func activateEmbeddedRoleIfNeeded(for state: CharacterAnimationState) {
        let desired = roleForState(state)
        guard let nextPlayers = playersByRole[desired] else { return }
        activeClipRole = desired
        for p in nextPlayers {
            p.speed = (desired == .dash) ? 1.55 : 1.0
            p.play()
        }
    }

    private func transitionEmbeddedClipIfNeeded(to state: CharacterAnimationState) {
        let desired = roleForState(state)
        guard desired != activeClipRole else {
            // Trường hợp kích hoạt lại hit liên tiếp thì tua lại từ đầu clip hit
            if desired == .hit, let hitPlayers = playersByRole[.hit] {
                for p in hitPlayers { p.play() }
            }
            return
        }

        if let prev = activeClipRole, let prevPlayers = playersByRole[prev] {
            for p in prevPlayers {
                p.stop(withBlendOutDuration: TimeInterval(Self.blendDuration))
            }
        }

        if let nextPlayers = playersByRole[desired] {
            activeClipRole = desired
            let initialSpeed: CGFloat
            switch desired {
            case .run:
                initialSpeed = CGFloat(max(0.25, min(3.2, latestRunSpeed / Self.referenceRunSpeed)))
            case .dash:
                initialSpeed = 1.55
            case .idle, .hit:
                initialSpeed = 1.0
            }
            for p in nextPlayers {
                p.speed = initialSpeed
                p.play()
            }
        } else {
            activeClipRole = nil
        }
    }
}

// MARK: - HeroVisualInstance

/// Thực thể hiển thị nhân vật 3D hoàn chỉnh (Tướng người chơi hoặc Tướng địch) tuân thủ hợp đồng 1:1 mét:
/// - Chiều cao tổng chuẩn xác `1.80m`.
/// - Điểm thấp nhất của bàn chân chạm đúng mặt đất `y = 0.0`.
/// - Tâm ngang tại `(x = 0, z = 0)`, mặt hướng về trục `+Z` cục bộ.
/// - Tách biệt `rootNode` (vị trí mặt đất cho vòng chân & thanh máu nổi) khỏi `facingPivot` và `motionPivot`.
final class HeroVisualInstance {
    /// Node gốc đặt tại `(worldX, 0.0, worldZ)`. Gắn vòng định vị dưới chân hoặc thanh máu nổi vào đây sẽ không bị rung nghiêng.
    let rootNode: SCNNode
    /// Node xoay hướng mặt quanh trục Y (`eulerAngles.y = atan2(dir.x, dir.y)` đưa trục `+Z` hướng về phía chạy).
    let facingPivot: SCNNode
    /// Node nhún nhảy / nghiêng thân do `CharacterAnimationController` điều khiển.
    let motionPivot: SCNNode
    /// Node chứa mesh nhân vật 3D đã chuẩn hóa đúng `1.80m` và chân tại `y = 0.0`.
    let modelNode: SCNNode

    let animationController: CharacterAnimationController
    let sourceKind: ModelSourceKind
    let normalization: CharacterNormalizationResult
    /// Danh sách material riêng biệt của thực thể này (đã tách bản sao để hiệu ứng nháy đỏ trúng đòn không ảnh hưởng tướng khác).
    let uniqueMaterials: [SCNMaterial]

    init(
        clonedModelNode: SCNNode,
        clips: [ExtractedAnimationClip],
        sourceKind: ModelSourceKind,
        normalization: CharacterNormalizationResult
    ) {
        self.rootNode = SCNNode()
        self.rootNode.name = "hero_visual_root"

        self.facingPivot = SCNNode()
        self.facingPivot.name = "hero_facing_pivot"
        self.rootNode.addChildNode(self.facingPivot)

        self.motionPivot = SCNNode()
        self.motionPivot.name = "hero_motion_pivot"
        self.facingPivot.addChildNode(self.motionPivot)

        self.modelNode = clonedModelNode
        self.uniqueMaterials = Self.makeUniqueMaterials(in: clonedModelNode)
        self.motionPivot.addChildNode(self.modelNode)

        self.sourceKind = sourceKind
        self.normalization = normalization
        self.animationController = CharacterAnimationController(
            motionPivot: self.motionPivot,
            modelRoot: self.modelNode,
            clips: clips
        )
    }

    /// Cập nhật vị trí mặt đất `(x, z)`, góc xoay mặt `facingYaw` (rad) và trạng thái hoạt ảnh trong 1 lệnh gọn nhẹ.
    func update(
        dt: Float,
        worldPosition: SIMD2<Float>,
        facingYaw: Float,
        state: CharacterAnimationState
    ) {
        rootNode.simdPosition = SIMD3<Float>(worldPosition.x, 0.0, worldPosition.y)
        facingPivot.eulerAngles.y = facingYaw
        animationController.update(dt: dt, state: state)
    }

    /// Chỉ cập nhật hoạt ảnh khi hệ thống bên ngoài tự điều khiển `rootNode.position` và `facingPivot`.
    func updateAnimation(dt: Float, state: CharacterAnimationState) {
        animationController.update(dt: dt, state: state)
    }

    /// Kích hoạt phản ứng giật lùi khi trúng chiêu (`0.22s`).
    func triggerHit(duration: Float = 0.22) {
        animationController.triggerHitReaction(duration: duration)
    }

    /// Điều chỉnh độ trong suốt tàng hình khi bước vào Bụi Cỏ sông (`1.0` bình thường, `~0.48` nấp bụi cỏ).
    func setBrushStealth(isInsideBrush: Bool) {
        let targetOpacity: CGFloat = isInsideBrush ? 0.48 : 1.0
        if abs(modelNode.opacity - targetOpacity) > 0.01 {
            modelNode.opacity = targetOpacity
        }
    }

    /// Tách riêng bản sao `SCNGeometry` & `SCNMaterial` cho từng nhân vật (vẫn chia sẻ GPU vertex buffers)
    /// giúp hiệu ứng chớp đỏ `emission` khi trúng đòn không làm nháy lây sang các nhân vật dùng chung `.glb`.
    private static func makeUniqueMaterials(in root: SCNNode) -> [SCNMaterial] {
        var collected: [SCNMaterial] = []

        func visit(_ node: SCNNode) {
            if let geo = node.geometry, let copiedGeo = geo.copy() as? SCNGeometry {
                let copiedMats: [SCNMaterial] = geo.materials.map { mat in
                    if let m = mat.copy() as? SCNMaterial {
                        return m
                    }
                    return mat
                }
                copiedGeo.materials = copiedMats
                node.geometry = copiedGeo
                collected.append(contentsOf: copiedMats)
            }
            for child in node.childNodes {
                visit(child)
            }
        }

        visit(root)
        return collected
    }
}

// MARK: - Loaded Prototype & Catalog

/// Bản mẫu 3D đã nạp & chuẩn hóa sẵn trong bộ nhớ để nhân bản tức thì không gây khựng khung hình.
struct LoadedModelPrototype {
    let prototypeNode: SCNNode
    let clips: [ExtractedAnimationClip]
    let sourceKind: ModelSourceKind
    let normalization: CharacterNormalizationResult?
}

/// Danh mục kết quả sau khi quét và nạp toàn bộ `hero.glb`, `enemy.glb`, `map.glb`.
struct LoadedModelCatalog: Sendable {
    let heroSource: ModelSourceKind
    let enemySource: ModelSourceKind
    let mapSource: ModelSourceKind
    let diagnostics: [String]
}

// MARK: - LocalModelLoader

/// Bộ nạp tài nguyên 3D cục bộ bất đồng bộ (`async`) cho Đấu Trường Liên Quân 1:1 mét:
/// - Tự động tìm file `.glb`, `.usdz`, `.scn`, `.dae` (và cảnh báo thân thiện nếu gặp `.fbx`) tại:
///   1) `Documents/assets/models/` (cho phép người chơi chép model thật qua Files / Finder / iTunes File Sharing).
///   2) `Bundle.main` (`assets/models/` hoặc thư mục gốc Bundle).
/// - Tích hợp bộ giải mã nhị phân **glTF 2.0 (`.glb`) thuần Swift -> `SCNNode`** (`GLBSceneBuilder`).
/// - Tự động đo Bounding Box đệ quy & chuẩn hóa chiều cao nhân vật đúng **`1.80m`**, chân chạm **`y = 0.0`**.
/// - Tự động lùi về mô hình 3D stylized low-poly `1.80m` có khớp chuyển động nếu thư mục rỗng.
final class LocalModelLoader {
    static let shared = LocalModelLoader()

    /// Chiều cao tiêu chuẩn nhân vật MOBA trong thế giới 1:1 mét (`1.80m`).
    static let standardCharacterHeightMeters: Float = 1.80

    private static let supportedExtensions = ["glb", "usdz", "scn", "dae", "fbx"]

    private let cacheLock = NSLock()
    private var cachedHeroPrototype: LoadedModelPrototype?
    private var cachedEnemyPrototype: LoadedModelPrototype?
    private var cachedMapPrototype: LoadedModelPrototype?
    private var perChampionPrototypes: [String: LoadedModelPrototype] = [:]
    private var lastCatalog: LoadedModelCatalog?

    init() {
        ensureDocumentsModelsDirectoryExists()
    }

    // MARK: - Directory Management

    /// Đường dẫn `Documents/assets/models/` trên iPhone để người dùng dễ dàng chép `hero.glb`, `enemy.glb`, `map.glb`.
    var documentsModelsDirectoryURL: URL? {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        return docs
            .appendingPathComponent("assets", isDirectory: true)
            .appendingPathComponent("models", isDirectory: true)
    }

    /// Tạo sẵn thư mục `Documents/assets/models/` nếu chưa tồn tại để hiển thị ngay trong ứng dụng Tệp (Files).
    func ensureDocumentsModelsDirectoryExists() {
        guard let dir = documentsModelsDirectoryURL else { return }
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    // MARK: - Async Preload Entry Point

    /// Quét và nạp bất đồng bộ toàn bộ `hero.glb`, `enemy.glb`, `map.glb` trên luồng nền,
    /// đồng thời gửi tiến trình chi tiết về `ModelLoadingOverlayView`.
    @discardableResult
    func preloadAllAssets(
        progressHandler: (@Sendable (ModelLoadingSnapshot) -> Void)? = nil
    ) async -> LoadedModelCatalog {
        ensureDocumentsModelsDirectoryExists()

        return await Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else {
                return LoadedModelCatalog(
                    heroSource: .proceduralFallback,
                    enemySource: .proceduralFallback,
                    mapSource: .proceduralFallback,
                    diagnostics: []
                )
            }

            var snapshot = ModelLoadingSnapshot.initial
            progressHandler?(snapshot)

            var allDiagnostics: [String] = []

            // 1. Nạp Hero (0% -> 35%)
            snapshot.currentSlot = .hero
            snapshot.progress = 0.06
            snapshot.statusMessage = "Đang kiểm tra mô hình tướng người chơi (hero.glb)..."
            Self.updateStep(&snapshot.steps, slot: .hero, phase: .scanning)
            progressHandler?(snapshot)

            let heroProto = self.loadSlotPrototypeSync(
                slot: .hero,
                normalizeToHeroHeight: true,
                diagnostics: &allDiagnostics,
                onParsingFile: { filename in
                    snapshot.progress = 0.18
                    snapshot.statusMessage = "Đang giải mã \(filename) và chuẩn hóa 1.80m..."
                    Self.updateStep(&snapshot.steps, slot: .hero, phase: .parsing(filename: filename))
                    progressHandler?(snapshot)
                }
            )
            let heroSource = heroProto?.sourceKind ?? .proceduralFallback
            Self.updateStep(&snapshot.steps, slot: .hero, phase: .completed(heroSource))
            snapshot.progress = 0.35
            snapshot.diagnostics = allDiagnostics
            progressHandler?(snapshot)

            // 2. Nạp Enemy (35% -> 70%)
            snapshot.currentSlot = .enemy
            snapshot.progress = 0.42
            snapshot.statusMessage = "Đang kiểm tra mô hình tướng địch (enemy.glb)..."
            Self.updateStep(&snapshot.steps, slot: .enemy, phase: .scanning)
            progressHandler?(snapshot)

            let enemyProto = self.loadSlotPrototypeSync(
                slot: .enemy,
                normalizeToHeroHeight: true,
                diagnostics: &allDiagnostics,
                onParsingFile: { filename in
                    snapshot.progress = 0.55
                    snapshot.statusMessage = "Đang giải mã \(filename) và chuẩn hóa 1.80m..."
                    Self.updateStep(&snapshot.steps, slot: .enemy, phase: .parsing(filename: filename))
                    progressHandler?(snapshot)
                }
            )
            let enemySource = enemyProto?.sourceKind ?? .proceduralFallback
            Self.updateStep(&snapshot.steps, slot: .enemy, phase: .completed(enemySource))
            snapshot.progress = 0.70
            snapshot.diagnostics = allDiagnostics
            progressHandler?(snapshot)

            // 3. Nạp Map (70% -> 100%)
            snapshot.currentSlot = .map
            snapshot.progress = 0.76
            snapshot.statusMessage = "Đang kiểm tra bản đồ Đường Giữa (map.glb)..."
            Self.updateStep(&snapshot.steps, slot: .map, phase: .scanning)
            progressHandler?(snapshot)

            let mapProto = self.loadSlotPrototypeSync(
                slot: .map,
                normalizeToHeroHeight: false,
                diagnostics: &allDiagnostics,
                onParsingFile: { filename in
                    snapshot.progress = 0.88
                    snapshot.statusMessage = "Đang dựng cảnh quan 3D từ \(filename)..."
                    Self.updateStep(&snapshot.steps, slot: .map, phase: .parsing(filename: filename))
                    progressHandler?(snapshot)
                }
            )
            let mapSource = mapProto?.sourceKind ?? .proceduralFallback
            Self.updateStep(&snapshot.steps, slot: .map, phase: .completed(mapSource))

            // Quét thêm các file đặt tên riêng theo mã tướng (nếu người chơi chép nakroth.glb, grakk_hook.glb...)
            var perChamp: [String: LoadedModelPrototype] = [:]
            for playable in PlayableHeroDefinition.allPlayable {
                let candidateStems = [playable.id, playable.name.lowercased()]
                if let custom = self.loadNamedCharacterPrototypeSync(stems: candidateStems, diagnostics: &allDiagnostics) {
                    perChamp[playable.id] = custom
                }
            }
            for enemy in HeroSkillDefinition.allSixteen {
                let cleanName = enemy.heroName
                    .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                    .replacingOccurrences(of: "đ", with: "d")
                    .replacingOccurrences(of: " ", with: "_")
                let candidateStems = [enemy.id, cleanName]
                if let custom = self.loadNamedCharacterPrototypeSync(stems: candidateStems, diagnostics: &allDiagnostics) {
                    perChamp[enemy.id] = custom
                }
            }

            let catalog = LoadedModelCatalog(
                heroSource: heroSource,
                enemySource: enemySource,
                mapSource: mapSource,
                diagnostics: allDiagnostics
            )

            self.cacheLock.lock()
            self.cachedHeroPrototype = heroProto
            self.cachedEnemyPrototype = enemyProto
            self.cachedMapPrototype = mapProto
            self.perChampionPrototypes = perChamp
            self.lastCatalog = catalog
            self.cacheLock.unlock()

            snapshot.progress = 1.0
            snapshot.diagnostics = allDiagnostics
            snapshot.statusMessage = "Sẵn sàng vào Đấu Trường 3D (Tỷ lệ thực 1:1m)!"
            snapshot.isFinished = true
            progressHandler?(snapshot)

            return catalog
        }.value
    }

    /// Trả về danh mục tài nguyên đã nạp gần nhất (nếu đã chạy `preloadAllAssets`).
    var currentCatalog: LoadedModelCatalog? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return lastCatalog
    }

    // MARK: - Async & Instant Character / Map Instantiation

    /// Nạp bất đồng bộ thực thể tướng người chơi (tự động nạp kho nếu chưa preload).
    func loadHeroVisual(for hero: PlayableHeroDefinition) async -> HeroVisualInstance {
        if currentCatalog == nil {
            _ = await preloadAllAssets()
        }
        return makeHeroVisualInstance(for: hero)
    }

    /// Nạp bất đồng bộ thực thể tướng địch (tự động nạp kho nếu chưa preload).
    func loadEnemyVisual(for enemy: HeroSkillDefinition) async -> HeroVisualInstance {
        if currentCatalog == nil {
            _ = await preloadAllAssets()
        }
        return makeEnemyVisualInstance(for: enemy)
    }

    /// Tạo ngay thực thể 3D `1.80m` cho tướng người chơi (dùng model `.glb` đã cache hoặc model 3D tích hợp `1.80m`).
    func makeHeroVisualInstance(for hero: PlayableHeroDefinition) -> HeroVisualInstance {
        cacheLock.lock()
        let proto = perChampionPrototypes[hero.id] ?? cachedHeroPrototype
        let fallbackSource = lastCatalog?.heroSource ?? .proceduralFallback
        cacheLock.unlock()

        if let proto, let norm = proto.normalization {
            return HeroVisualInstance(
                clonedModelNode: proto.prototypeNode.clone(),
                clips: proto.clips,
                sourceKind: proto.sourceKind,
                normalization: norm
            )
        }

        let builtInNode = ProceduralMOBAChampionBuilder.buildArticulatedChampion(
            archetype: hero.archetype,
            primaryColor: hero.primaryColor.uiColor,
            secondaryColor: hero.secondaryColor.uiColor,
            isEnemyPhantom: false
        )
        let norm = Self.normalizeCharacterNode(builtInNode, targetHeight: Self.standardCharacterHeightMeters)
        let effectiveSource: ModelSourceKind = {
            if case .fbxUnsupportedFallback = fallbackSource { return fallbackSource }
            return .proceduralFallback
        }()
        return HeroVisualInstance(
            clonedModelNode: builtInNode,
            clips: [],
            sourceKind: effectiveSource,
            normalization: norm
        )
    }

    /// Tạo ngay thực thể 3D `1.80m` cho tướng địch tung chiêu (dùng `enemy.glb` hoặc model 3D tích hợp riêng từng vị tướng).
    func makeEnemyVisualInstance(for enemy: HeroSkillDefinition) -> HeroVisualInstance {
        cacheLock.lock()
        let proto = perChampionPrototypes[enemy.id] ?? cachedEnemyPrototype
        let fallbackSource = lastCatalog?.enemySource ?? .proceduralFallback
        cacheLock.unlock()

        if let proto, let norm = proto.normalization {
            return HeroVisualInstance(
                clonedModelNode: proto.prototypeNode.clone(),
                clips: proto.clips,
                sourceKind: proto.sourceKind,
                normalization: norm
            )
        }

        let builtInNode = ProceduralMOBAChampionBuilder.buildArticulatedChampion(
            archetype: enemy.archetype,
            primaryColor: enemy.color.uiColor,
            secondaryColor: UIColor(red: 0.16, green: 0.11, blue: 0.20, alpha: 1.0),
            isEnemyPhantom: true
        )
        let norm = Self.normalizeCharacterNode(builtInNode, targetHeight: Self.standardCharacterHeightMeters)
        let effectiveSource: ModelSourceKind = {
            if case .fbxUnsupportedFallback = fallbackSource { return fallbackSource }
            return .proceduralFallback
        }()
        return HeroVisualInstance(
            clonedModelNode: builtInNode,
            clips: [],
            sourceKind: effectiveSource,
            normalization: norm
        )
    }

    /// Trả về bản sao `SCNNode` của `map.glb` nếu người chơi chép bản đồ tùy chỉnh vào `assets/models/`,
    /// hoặc `nil` để hệ thống dựng Đấu Trường Đường Giữa 1:1m mặc định.
    func makeCustomMapNode(targetHorizontalSpanMeters: Float? = nil) -> SCNNode? {
        cacheLock.lock()
        let proto = cachedMapPrototype
        cacheLock.unlock()

        guard let proto else { return nil }
        let cloned = proto.prototypeNode.clone()
        if let targetSpan = targetHorizontalSpanMeters, targetSpan > 1.0,
           let bounds = Self.computeExactHierarchyBounds(of: cloned) {
            let spanX = bounds.max.x - bounds.min.x
            let spanZ = bounds.max.z - bounds.min.z
            let maxHoriz = max(spanX, spanZ)
            if maxHoriz.isFinite, maxHoriz > 1e-3 {
                let s = targetSpan / maxHoriz
                let cx = (bounds.min.x + bounds.max.x) * 0.5
                let cz = (bounds.min.z + bounds.max.z) * 0.5
                cloned.simdScale = SIMD3<Float>(repeating: s)
                cloned.simdPosition = SIMD3<Float>(-cx * s, -bounds.min.y * s, -cz * s)
            }
        }
        return cloned
    }

    // MARK: - Automatic Bounding-Box Measurement & 1.80m Auto-Scaler

    /// Đo đạc chính xác Bounding Box đệ quy trên toàn bộ các node con có `geometry` và tự động co giãn đồng nhất
    /// để tổng chiều cao nhân vật bằng đúng **`1.80` mét**, điểm thấp nhất của bàn chân chạm đúng **`y = 0.0`**,
    /// và tâm ngang đặt tại **`(x = 0, z = 0)`** mà không làm hỏng hoạt ảnh xương bên trong.
    @discardableResult
    static func normalizeCharacterNode(
        _ characterNode: SCNNode,
        targetHeight: Float = LocalModelLoader.standardCharacterHeightMeters
    ) -> CharacterNormalizationResult {
        let safeTargetHeight = (targetHeight.isFinite && targetHeight > 0.05) ? targetHeight : 1.80

        guard let bounds = computeExactHierarchyBounds(of: characterNode) else {
            return CharacterNormalizationResult(
                rawBoundsMin: .zero,
                rawBoundsMax: SIMD3<Float>(0, safeTargetHeight, 0),
                rawHeightMeters: safeTargetHeight,
                appliedUniformScale: 1.0,
                normalizedHeightMeters: safeTargetHeight,
                appliedTranslationOffset: .zero
            )
        }

        let rawMin = bounds.min
        let rawMax = bounds.max
        let rawHeight = rawMax.y - rawMin.y

        guard rawHeight.isFinite, rawHeight > 1e-4 else {
            return CharacterNormalizationResult(
                rawBoundsMin: rawMin,
                rawBoundsMax: rawMax,
                rawHeightMeters: 0,
                appliedUniformScale: 1.0,
                normalizedHeightMeters: safeTargetHeight,
                appliedTranslationOffset: .zero
            )
        }

        let centerX = (rawMin.x + rawMax.x) * 0.5
        let minY = rawMin.y
        let centerZ = (rawMin.z + rawMax.z) * 0.5
        let uniformScale = safeTargetHeight / rawHeight

        let offset = SIMD3<Float>(
            -centerX * uniformScale,
            -minY * uniformScale,
            -centerZ * uniformScale
        )

        // Nếu node đã nằm chuẩn ở y = 0, tâm (0, 0) và cao đúng targetHeight thì không cần bọc thêm pivot
        if abs(rawHeight - safeTargetHeight) < 1e-3,
           abs(minY) < 1e-3,
           abs(centerX) < 1e-3,
           abs(centerZ) < 1e-3 {
            return CharacterNormalizationResult(
                rawBoundsMin: rawMin,
                rawBoundsMax: rawMax,
                rawHeightMeters: rawHeight,
                appliedUniformScale: 1.0,
                normalizedHeightMeters: rawHeight,
                appliedTranslationOffset: .zero
            )
        }

        // Bọc toàn bộ nội dung vào `__normalized_pivot` để giữ `characterNode` ở scale (1,1,1)
        // và bảo toàn hệ tọa độ cục bộ cho mọi CAKeyframeAnimation bên trong cây xương glTF!
        let wrapper = SCNNode()
        wrapper.name = "__normalized_pivot"

        if let directGeo = characterNode.geometry {
            let meshChild = SCNNode(geometry: directGeo)
            meshChild.name = characterNode.name ?? "__direct_mesh"
            characterNode.geometry = nil
            wrapper.addChildNode(meshChild)
        }

        let existingChildren = characterNode.childNodes
        for child in existingChildren {
            child.removeFromParentNode()
            wrapper.addChildNode(child)
        }

        wrapper.simdScale = SIMD3<Float>(repeating: uniformScale)
        wrapper.simdPosition = offset
        characterNode.addChildNode(wrapper)

        return CharacterNormalizationResult(
            rawBoundsMin: rawMin,
            rawBoundsMax: rawMax,
            rawHeightMeters: rawHeight,
            appliedUniformScale: uniformScale,
            normalizedHeightMeters: safeTargetHeight,
            appliedTranslationOffset: offset
        )
    }

    /// Phương thức tiện ích gọi trực tiếp trên instance `LocalModelLoader`.
    @discardableResult
    func normalizeCharacterNode(
        _ characterNode: SCNNode,
        targetHeight: Float = LocalModelLoader.standardCharacterHeightMeters
    ) -> CharacterNormalizationResult {
        Self.normalizeCharacterNode(characterNode, targetHeight: targetHeight)
    }

    /// Tính chính xác `(minVec, maxVec)` trong không gian cục bộ của `root` bằng cách nhân ma trận biến đổi 4x4
    /// tích lũy qua từng bậc cha-con cho 8 đỉnh hộp bao của mọi `SCNGeometry`.
    static func computeExactHierarchyBounds(of root: SCNNode) -> (min: SIMD3<Float>, max: SIMD3<Float>)? {
        var globalMin = SIMD3<Float>(repeating: Float.greatestFiniteMagnitude)
        var globalMax = SIMD3<Float>(repeating: -Float.greatestFiniteMagnitude)
        var foundAnyGeometry = false

        func traverse(_ node: SCNNode, accumTransform: simd_float4x4) {
            if node.name == "__ignore_bounds" { return }

            if let geo = node.geometry {
                let (bMin, bMax) = geo.boundingBox
                let minV = SIMD3<Float>(bMin.x, bMin.y, bMin.z)
                let maxV = SIMD3<Float>(bMax.x, bMax.y, bMax.z)

                let validBox = minV.x.isFinite && minV.y.isFinite && minV.z.isFinite
                    && maxV.x.isFinite && maxV.y.isFinite && maxV.z.isFinite
                    && (maxV.x >= minV.x) && (maxV.y >= minV.y) && (maxV.z >= minV.z)
                    && ((maxV.x - minV.x) > 1e-6 || (maxV.y - minV.y) > 1e-6 || (maxV.z - minV.z) > 1e-6)

                if validBox {
                    let xs = [minV.x, maxV.x]
                    let ys = [minV.y, maxV.y]
                    let zs = [minV.z, maxV.z]
                    for x in xs {
                        for y in ys {
                            for z in zs {
                                let transformed = accumTransform * SIMD4<Float>(x, y, z, 1.0)
                                let p = SIMD3<Float>(transformed.x, transformed.y, transformed.z)
                                if p.x.isFinite && p.y.isFinite && p.z.isFinite {
                                    globalMin = simd_min(globalMin, p)
                                    globalMax = simd_max(globalMax, p)
                                    foundAnyGeometry = true
                                }
                            }
                        }
                    }
                }
            }

            for child in node.childNodes {
                let childAccum = simd_mul(accumTransform, child.simdTransform)
                traverse(child, accumTransform: childAccum)
            }
        }

        traverse(root, accumTransform: matrix_identity_float4x4)
        return foundAnyGeometry ? (globalMin, globalMax) : nil
    }

    // MARK: - Internal File Discovery & Format Dispatch

    private struct CandidateAssetFile {
        let url: URL
        let ext: String
        let isFromDocuments: Bool

        var filename: String { url.lastPathComponent }
    }

    private static func updateStep(
        _ steps: inout [ModelAssetStepReport],
        slot: ModelAssetSlot,
        phase: ModelAssetStepReport.StepPhase
    ) {
        if let idx = steps.firstIndex(where: { $0.slot == slot }) {
            steps[idx].phase = phase
        }
    }

    private func discoverCandidates(forStems stems: [String]) -> [CandidateAssetFile] {
        var results: [CandidateAssetFile] = []
        let fm = FileManager.default

        // 1. Ưu tiên thư mục Documents/assets/models/ (và thư mục gốc Documents phòng khi kéo thả qua Finder/iTunes)
        var docSearchDirs: [URL] = []
        if let modelsDir = documentsModelsDirectoryURL {
            docSearchDirs.append(modelsDir)
        }
        if let rootDocs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            docSearchDirs.append(rootDocs)
        }

        for dir in docSearchDirs {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else {
                continue
            }
            for stem in stems {
                for ext in Self.supportedExtensions {
                    let targetName = "\(stem).\(ext)".lowercased()
                    if let matched = items.first(where: { $0.lastPathComponent.lowercased() == targetName }) {
                        results.append(CandidateAssetFile(url: matched, ext: ext, isFromDocuments: true))
                    }
                }
            }
        }

        // 2. Quét trong App Bundle (assets/models/ và root Bundle)
        let bundleSubdirs: [String?] = ["assets/models", "Resources/assets/models", "models", nil]
        for stem in stems {
            for ext in Self.supportedExtensions {
                for sub in bundleSubdirs {
                    if let url = Bundle.main.url(forResource: stem, withExtension: ext, subdirectory: sub) {
                        if !results.contains(where: { $0.url == url }) {
                            results.append(CandidateAssetFile(url: url, ext: ext, isFromDocuments: false))
                        }
                    }
                }
            }
        }

        return results
    }

    private func loadSlotPrototypeSync(
        slot: ModelAssetSlot,
        normalizeToHeroHeight: Bool,
        diagnostics: inout [String],
        onParsingFile: ((String) -> Void)?
    ) -> LoadedModelPrototype? {
        let candidates = discoverCandidates(forStems: [slot.baseStem])
        return loadFirstValidCandidate(
            candidates,
            normalizeToHeroHeight: normalizeToHeroHeight,
            diagnostics: &diagnostics,
            onParsingFile: onParsingFile
        )
    }

    private func loadNamedCharacterPrototypeSync(
        stems: [String],
        diagnostics: inout [String]
    ) -> LoadedModelPrototype? {
        let candidates = discoverCandidates(forStems: stems)
        guard !candidates.isEmpty else { return nil }
        return loadFirstValidCandidate(
            candidates,
            normalizeToHeroHeight: true,
            diagnostics: &diagnostics,
            onParsingFile: nil
        )
    }

    private func loadFirstValidCandidate(
        _ candidates: [CandidateAssetFile],
        normalizeToHeroHeight: Bool,
        diagnostics: inout [String],
        onParsingFile: ((String) -> Void)?
    ) -> LoadedModelPrototype? {
        var sawUnsupportedFBXFilename: String?

        for candidate in candidates {
            if candidate.ext == "fbx" {
                let msg = "[LocalModelLoader] Phát hiện '\(candidate.filename)': iOS không tích hợp bộ giải mã độc quyền Autodesk FBX SDK lúc chạy. Vui lòng xuất sang '.glb' (glTF 2.0 Binary) hoặc '.usdz' (Blender -> Export glTF 2.0) để nạp trực tiếp. Đang chuyển an toàn sang model 3D 1.80m tích hợp!"
                print(msg)
                diagnostics.append(msg)
                sawUnsupportedFBXFilename = candidate.filename
                continue
            }

            onParsingFile?(candidate.filename)

            do {
                let parsed: (rootNode: SCNNode, clips: [ExtractedAnimationClip])
                if candidate.ext == "glb" {
                    let data = try Data(contentsOf: candidate.url, options: [.mappedIfSafe])
                    parsed = try GLBSceneBuilder.buildScene(from: data, debugName: candidate.filename)
                } else {
                    parsed = try Self.loadAppleNativeScene(from: candidate.url)
                }

                // Kiểm tra model thực sự có ít nhất 1 hình học hợp lệ
                guard Self.computeExactHierarchyBounds(of: parsed.rootNode) != nil else {
                    let msg = "[LocalModelLoader] File '\(candidate.filename)' không chứa lưới đa giác 3D hợp lệ. Đang dùng model dự phòng."
                    print(msg)
                    diagnostics.append(msg)
                    continue
                }

                let norm: CharacterNormalizationResult?
                if normalizeToHeroHeight {
                    let res = Self.normalizeCharacterNode(
                        parsed.rootNode,
                        targetHeight: Self.standardCharacterHeightMeters
                    )
                    norm = res
                    let okMsg = String(
                        format: "[LocalModelLoader] Đã nạp '%@' (cao gốc %.2fm -> chuẩn hóa 1.80m, scale %.3fx, %d clip hoạt ảnh).",
                        candidate.filename,
                        res.rawHeightMeters,
                        res.appliedUniformScale,
                        parsed.clips.count
                    )
                    print(okMsg)
                } else {
                    norm = nil
                    print("[LocalModelLoader] Đã nạp bản đồ tùy chỉnh '\(candidate.filename)'.")
                }

                let source: ModelSourceKind = candidate.isFromDocuments
                    ? .documentsLocal(filename: candidate.filename)
                    : .bundleLocal(filename: candidate.filename)

                return LoadedModelPrototype(
                    prototypeNode: parsed.rootNode,
                    clips: parsed.clips,
                    sourceKind: source,
                    normalization: norm
                )
            } catch {
                let errMsg = "[LocalModelLoader] Không thể đọc '\(candidate.filename)' (\(error.localizedDescription)). Tự động chuyển sang model 3D tích hợp an toàn."
                print(errMsg)
                diagnostics.append(errMsg)
            }
        }

        if let fbxName = sawUnsupportedFBXFilename, normalizeToHeroHeight {
            // Ghi nhận trạng thái cảnh báo FBX để giao diện hiển thị gợi ý chuyển đổi sang .glb
            let builtIn = ProceduralMOBAChampionBuilder.buildArticulatedChampion(
                archetype: .twinCyberBlades,
                primaryColor: UIColor(red: 0.18, green: 0.88, blue: 1.0, alpha: 1.0),
                secondaryColor: UIColor(red: 0.12, green: 0.24, blue: 0.48, alpha: 1.0),
                isEnemyPhantom: false
            )
            let norm = Self.normalizeCharacterNode(builtIn, targetHeight: Self.standardCharacterHeightMeters)
            return LoadedModelPrototype(
                prototypeNode: builtIn,
                clips: [],
                sourceKind: .fbxUnsupportedFallback(filename: fbxName),
                normalization: norm
            )
        }

        return nil
    }

    /// Nạp các định dạng 3D được Apple SceneKit hỗ trợ sẵn (`.usdz`, `.scn`, `.dae`).
    private static func loadAppleNativeScene(from url: URL) throws -> (rootNode: SCNNode, clips: [ExtractedAnimationClip]) {
        let options: [SCNSceneSource.LoadingOption: Any] = [
            .checkConsistency: true,
            .flattenScene: false
        ]
        let scene = try SCNScene(url: url, options: options)
        let container = SCNNode()
        container.name = url.deletingPathExtension().lastPathComponent

        var extractedChannels: [ExtractedNodeChannelAnimation] = []
        var maxDuration: TimeInterval = 0
        var nodeCounter = 0

        for child in scene.rootNode.childNodes {
            let cloned = child.clone()
            container.addChildNode(cloned)
        }

        func harvestAnimations(in node: SCNNode) {
            let keys = node.animationKeys
            if !keys.isEmpty {
                let tagName: String
                if let existing = node.name, !existing.isEmpty {
                    tagName = existing
                } else {
                    tagName = "__native_anim_\(nodeCounter)"
                    node.name = tagName
                    nodeCounter += 1
                }
                for key in keys {
                    if let player = node.animationPlayer(forKey: key) {
                        let animCopy = (player.animation.copy() as? SCNAnimation) ?? player.animation
                        maxDuration = max(maxDuration, animCopy.duration)
                        extractedChannels.append(
                            ExtractedNodeChannelAnimation(
                                targetNodeName: tagName,
                                channelKey: key,
                                scnAnimation: animCopy
                            )
                        )
                    }
                }
                node.removeAllAnimations()
            }
            for c in node.childNodes {
                harvestAnimations(in: c)
            }
        }

        harvestAnimations(in: container)

        var clips: [ExtractedAnimationClip] = []
        if !extractedChannels.isEmpty {
            clips.append(
                ExtractedAnimationClip(
                    name: "run_idle_embedded",
                    duration: max(0.1, maxDuration),
                    channels: extractedChannels
                )
            )
        }
        return (container, clips)
    }
}

// MARK: - Native Binary glTF 2.0 (.glb) Parser -> SceneKit (GLBSceneBuilder)

enum GLBParseError: LocalizedError {
    case fileTooSmall(Int)
    case invalidMagic(UInt32)
    case unsupportedVersion(UInt32)
    case missingJSONChunk
    case malformedChunkBounds
    case jsonDecodingFailed(String)
    case noValidGeometry

    var errorDescription: String? {
        switch self {
        case .fileTooSmall(let bytes):
            return "File .glb quá ngắn (\(bytes) bytes)"
        case .invalidMagic(let magic):
            return String(format: "Header magic không phải glTF (0x%08X)", magic)
        case .unsupportedVersion(let ver):
            return "Phiên bản glTF \(ver) không được hỗ trợ (cần glTF 2.0)"
        case .missingJSONChunk:
            return "Thiếu khối cấu trúc JSON trong file .glb"
        case .malformedChunkBounds:
            return "Khối dữ liệu nhị phân .glb bị cắt cụt hoặc sai kích thước"
        case .jsonDecodingFailed(let detail):
            return "Lỗi cú pháp JSON glTF: \(detail)"
        case .noValidGeometry:
            return "Không tìm thấy mesh hợp lệ trong file .glb"
        }
    }
}

/// Bộ dựng cảnh `SCNNode` trực tiếp từ chuẩn nhị phân **glTF 2.0 (`.glb`)** trên iOS:
/// - Kiểm tra chặt chẽ mọi biên bộ nhớ (`Data`) và đọc byte không phụ thuộc căn lề (`ARM64` unaligned-safe).
/// - Dựng `SCNGeometry` từ `POSITION`, `NORMAL` (hoặc tự tính pháp tuyến mượt), `TEXCOORD_0`, `COLOR_0` và `indices` (`UInt8`/`UInt16`/`UInt32`).
/// - Tái tạo vật liệu `pbrMetallicRoughness` (`baseColorFactor` + ảnh PNG/JPEG nhúng trong `bufferView` qua `UIImage(data:)`).
/// - Dựng phân cấp cây `nodes` (`translation`, quaternion `rotation`, `scale`, `matrix` 4x4) và hoạt ảnh `animations` -> `CAKeyframeAnimation`.
enum GLBSceneBuilder {
    private static let glbMagic: UInt32 = 0x4654_6C67     // "glTF"
    private static let jsonChunkType: UInt32 = 0x4E4F_534A // "JSON"
    private static let binChunkType: UInt32 = 0x004E_4942  // "BIN\0"
    private static let maxAllowedVertexCount: Int = 1_500_000

    // MARK: - glTF 2.0 JSON Schema

    private struct GLTFDocument: Decodable {
        let scene: Int?
        let scenes: [GLTFScene]?
        let nodes: [GLTFNode]?
        let meshes: [GLTFMesh]?
        let accessors: [GLTFAccessor]?
        let bufferViews: [GLTFBufferView]?
        let buffers: [GLTFBuffer]?
        let materials: [GLTFMaterial]?
        let textures: [GLTFTexture]?
        let samplers: [GLTFSampler]?
        let images: [GLTFImage]?
        let animations: [GLTFAnimation]?
    }

    private struct GLTFScene: Decodable {
        let name: String?
        let nodes: [Int]?
    }

    private struct GLTFNode: Decodable {
        let name: String?
        let mesh: Int?
        let children: [Int]?
        let translation: [Float]?
        let rotation: [Float]?
        let scale: [Float]?
        let matrix: [Float]?
    }

    private struct GLTFMesh: Decodable {
        let name: String?
        let primitives: [GLTFPrimitive]?
    }

    private struct GLTFPrimitive: Decodable {
        let attributes: [String: Int]
        let indices: Int?
        let material: Int?
        let mode: Int?
    }

    private struct GLTFAccessor: Decodable {
        let bufferView: Int?
        let byteOffset: Int?
        let componentType: Int
        let normalized: Bool?
        let count: Int
        let type: String
    }

    private struct GLTFBufferView: Decodable {
        let buffer: Int
        let byteOffset: Int?
        let byteLength: Int
        let byteStride: Int?
    }

    private struct GLTFBuffer: Decodable {
        let byteLength: Int
        let uri: String?
    }

    private struct GLTFMaterial: Decodable {
        let name: String?
        let pbrMetallicRoughness: GLTFPBRMetallicRoughness?
        let normalTexture: GLTFTextureInfo?
        let emissiveTexture: GLTFTextureInfo?
        let emissiveFactor: [Float]?
        let alphaMode: String?
        let doubleSided: Bool?
    }

    private struct GLTFPBRMetallicRoughness: Decodable {
        let baseColorFactor: [Float]?
        let baseColorTexture: GLTFTextureInfo?
        let metallicFactor: Float?
        let roughnessFactor: Float?
    }

    private struct GLTFTextureInfo: Decodable {
        let index: Int
    }

    private struct GLTFTexture: Decodable {
        let sampler: Int?
        let source: Int?
    }

    private struct GLTFSampler: Decodable {
        let wrapS: Int?
        let wrapT: Int?
    }

    private struct GLTFImage: Decodable {
        let uri: String?
        let mimeType: String?
        let bufferView: Int?
        let name: String?
    }

    private struct GLTFAnimation: Decodable {
        let name: String?
        let channels: [GLTFAnimationChannel]?
        let samplers: [GLTFAnimationSampler]?
    }

    private struct GLTFAnimationChannel: Decodable {
        let sampler: Int
        let target: GLTFAnimationTarget
    }

    private struct GLTFAnimationTarget: Decodable {
        let node: Int?
        let path: String
    }

    private struct GLTFAnimationSampler: Decodable {
        let input: Int
        let interpolation: String?
        let output: Int
    }

    // MARK: - Safe Alignment-Agnostic Binary Reader

    private struct SafeBinaryView {
        let base: UnsafeRawBufferPointer

        var count: Int { base.count }

        func readUInt8(at offset: Int) -> UInt8? {
            guard offset >= 0, offset < base.count else { return nil }
            return base[offset]
        }

        func readInt8(at offset: Int) -> Int8? {
            guard let b = readUInt8(at: offset) else { return nil }
            return Int8(bitPattern: b)
        }

        func readUInt16LE(at offset: Int) -> UInt16? {
            guard base.count >= 2, offset >= 0, offset <= base.count - 2 else { return nil }
            return UInt16(base[offset]) | (UInt16(base[offset + 1]) << 8)
        }

        func readInt16LE(at offset: Int) -> Int16? {
            guard let u = readUInt16LE(at: offset) else { return nil }
            return Int16(bitPattern: u)
        }

        func readUInt32LE(at offset: Int) -> UInt32? {
            guard base.count >= 4, offset >= 0, offset <= base.count - 4 else { return nil }
            let b0 = UInt32(base[offset])
            let b1 = UInt32(base[offset + 1]) << 8
            let b2 = UInt32(base[offset + 2]) << 16
            let b3 = UInt32(base[offset + 3]) << 24
            return b0 | b1 | b2 | b3
        }

        func readFloat32LE(at offset: Int) -> Float? {
            guard let bits = readUInt32LE(at: offset) else { return nil }
            let value = Float(bitPattern: bits)
            return value.isFinite ? value : 0.0
        }
    }

    // MARK: - Public Entry Point

    static func buildScene(from glbData: Data, debugName: String = "model.glb") throws -> (rootNode: SCNNode, clips: [ExtractedAnimationClip]) {
        guard glbData.count >= 20 else {
            throw GLBParseError.fileTooSmall(glbData.count)
        }

        // 1. Đọc Header 12-byte & tách các chunk JSON / BIN an toàn tuyệt đối
        var jsonChunkData: Data?
        var binChunkData = Data()

        try glbData.withUnsafeBytes { rawBuf in
            let reader = SafeBinaryView(base: rawBuf)
            guard let magic = reader.readUInt32LE(at: 0),
                  let version = reader.readUInt32LE(at: 4),
                  let declaredLength = reader.readUInt32LE(at: 8) else {
                throw GLBParseError.fileTooSmall(glbData.count)
            }

            guard magic == glbMagic else {
                throw GLBParseError.invalidMagic(magic)
            }
            guard version == 2 else {
                throw GLBParseError.unsupportedVersion(version)
            }

            let effectiveEnd = min(rawBuf.count, max(20, Int(clamping: declaredLength)))
            var cursor = 12

            while cursor <= effectiveEnd - 8 {
                guard let chunkLenU32 = reader.readUInt32LE(at: cursor),
                      let chunkType = reader.readUInt32LE(at: cursor + 4) else {
                    break
                }
                let chunkLen = Int(clamping: chunkLenU32)
                let dataStart = cursor + 8
                guard chunkLen >= 0, chunkLen <= effectiveEnd - dataStart else {
                    throw GLBParseError.malformedChunkBounds
                }

                if chunkType == jsonChunkType, jsonChunkData == nil {
                    if let basePtr = rawBuf.baseAddress {
                        jsonChunkData = Data(bytes: basePtr.advanced(by: dataStart), count: chunkLen)
                    }
                } else if chunkType == binChunkType, binChunkData.isEmpty {
                    if let basePtr = rawBuf.baseAddress {
                        binChunkData = Data(bytes: basePtr.advanced(by: dataStart), count: chunkLen)
                    }
                }

                cursor = dataStart + chunkLen
            }
        }

        guard let validJSON = jsonChunkData else {
            throw GLBParseError.missingJSONChunk
        }

        let doc: GLTFDocument
        do {
            doc = try JSONDecoder().decode(GLTFDocument.self, from: validJSON)
        } catch {
            throw GLBParseError.jsonDecodingFailed(error.localizedDescription)
        }

        // 2. Giải quyết mảng bộ đệm nhị phân (chunk BIN 0 + hỗ trợ data URI base64 nếu có)
        let resolvedBuffers = resolveBuffers(doc: doc, primaryBinChunk: binChunkData)

        // 3. Giải mã sẵn ảnh nhúng (PNG / JPEG từ bufferView hoặc data URI) và vật liệu PBR
        let decodedImages = decodeEmbeddedImages(doc: doc, buffers: resolvedBuffers)
        let builtMaterials = buildMaterials(doc: doc, images: decodedImages)

        // 4. Dựng danh sách hình học theo từng mesh
        let builtMeshGeometries = buildAllMeshes(doc: doc, buffers: resolvedBuffers, materials: builtMaterials)

        // 5. Dựng cây phân cấp SCNNode từ scene mặc định
        let rootContainer = SCNNode()
        rootContainer.name = debugName

        let nodes = doc.nodes ?? []
        let rootNodeIndices: [Int] = {
            if let scenes = doc.scenes, !scenes.isEmpty {
                let sceneIdx = (doc.scene ?? 0)
                if sceneIdx >= 0, sceneIdx < scenes.count, let sceneNodes = scenes[sceneIdx].nodes {
                    return sceneNodes
                }
                if let firstNodes = scenes[0].nodes {
                    return firstNodes
                }
            }
            // Nếu file không khai báo scenes, tìm các node không phải con của node nào
            var childSet = Set<Int>()
            for n in nodes {
                for c in (n.children ?? []) { childSet.insert(c) }
            }
            return nodes.indices.filter { !childSet.contains($0) }
        }()

        var visitedNodes = Set<Int>()
        var totalAttachedGeometries = 0

        func buildNodeRecursive(index: Int) -> SCNNode? {
            guard index >= 0, index < nodes.count, !visitedNodes.contains(index) else {
                return nil
            }
            visitedNodes.insert(index)
            let gNode = nodes[index]

            let scnNode = SCNNode()
            // Đặt tên ổn định `__gltf_n<index>` để bộ điều khiển hoạt ảnh định vị chính xác node xương khi nhân bản!
            scnNode.name = "__gltf_n\(index)"

            // Áp dụng biến đổi cục bộ (Matrix 4x4 cột-chính hoặc TRS)
            if let m = gNode.matrix, m.count == 16, m.allSatisfy({ $0.isFinite }) {
                scnNode.simdTransform = simd_float4x4(
                    SIMD4<Float>(m[0],  m[1],  m[2],  m[3]),
                    SIMD4<Float>(m[4],  m[5],  m[6],  m[7]),
                    SIMD4<Float>(m[8],  m[9],  m[10], m[11]),
                    SIMD4<Float>(m[12], m[13], m[14], m[15])
                )
            } else {
                if let t = gNode.translation, t.count >= 3, t[0].isFinite, t[1].isFinite, t[2].isFinite {
                    scnNode.simdPosition = SIMD3<Float>(t[0], t[1], t[2])
                }
                if let r = gNode.rotation, r.count >= 4,
                   r[0].isFinite, r[1].isFinite, r[2].isFinite, r[3].isFinite {
                    let qVec = SIMD4<Float>(r[0], r[1], r[2], r[3])
                    let lenSq = simd_length_squared(qVec)
                    if lenSq > 1e-8 {
                        let normQ = qVec / sqrt(lenSq)
                        scnNode.simdOrientation = simd_quatf(ix: normQ.x, iy: normQ.y, iz: normQ.z, r: normQ.w)
                    }
                }
                if let s = gNode.scale, s.count >= 3, s[0].isFinite, s[1].isFinite, s[2].isFinite {
                    scnNode.simdScale = SIMD3<Float>(s[0], s[1], s[2])
                }
            }

            // Gắn các primitive hình học của mesh
            if let meshIdx = gNode.mesh,
               meshIdx >= 0,
               meshIdx < builtMeshGeometries.count {
                let primitives = builtMeshGeometries[meshIdx]
                if primitives.count == 1 {
                    scnNode.geometry = primitives[0]
                    totalAttachedGeometries += 1
                } else if primitives.count > 1 {
                    for (pIdx, geo) in primitives.enumerated() {
                        let primChild = SCNNode(geometry: geo)
                        primChild.name = "__gltf_n\(index)_prim\(pIdx)"
                        scnNode.addChildNode(primChild)
                        totalAttachedGeometries += 1
                    }
                }
            }

            // Đệ quy các node con
            if let children = gNode.children {
                for childIdx in children {
                    if let builtChild = buildNodeRecursive(index: childIdx) {
                        scnNode.addChildNode(builtChild)
                    }
                }
            }

            return scnNode
        }

        for rootIdx in rootNodeIndices {
            if let built = buildNodeRecursive(index: rootIdx) {
                rootContainer.addChildNode(built)
            }
        }

        // Trường hợp hiếm: file .glb chỉ khai báo meshes mà không có nodes
        if totalAttachedGeometries == 0 {
            for (mIdx, prims) in builtMeshGeometries.enumerated() {
                for (pIdx, geo) in prims.enumerated() {
                    let fallbackMeshNode = SCNNode(geometry: geo)
                    fallbackMeshNode.name = "__gltf_mesh\(mIdx)_p\(pIdx)"
                    rootContainer.addChildNode(fallbackMeshNode)
                    totalAttachedGeometries += 1
                }
            }
        }

        guard totalAttachedGeometries > 0 else {
            throw GLBParseError.noValidGeometry
        }

        // 6. Giải mã các clip hoạt ảnh biến đổi node (`animations` -> `CAKeyframeAnimation`)
        let extractedClips = extractAnimations(doc: doc, buffers: resolvedBuffers)
        return (rootContainer, extractedClips)
    }

    // MARK: - Buffers, Images & Materials Reconstruction

    private static func resolveBuffers(doc: GLTFDocument, primaryBinChunk: Data) -> [Data] {
        guard let gltfBuffers = doc.buffers, !gltfBuffers.isEmpty else {
            return primaryBinChunk.isEmpty ? [] : [primaryBinChunk]
        }

        var result: [Data] = []
        result.reserveCapacity(gltfBuffers.count)

        for (idx, bufDef) in gltfBuffers.enumerated() {
            if let uri = bufDef.uri, let decoded = decodeDataURI(uri) {
                result.append(decoded)
            } else if idx == 0 {
                result.append(primaryBinChunk)
            } else {
                result.append(Data())
            }
        }
        return result
    }

    private static func decodeDataURI(_ uri: String) -> Data? {
        guard uri.hasPrefix("data:"),
              let commaRange = uri.range(of: ";base64,") else {
            return nil
        }
        let b64 = String(uri[commaRange.upperBound...])
        return Data(base64Encoded: b64, options: .ignoreUnknownCharacters)
    }

    private static func sliceBufferView(_ bvIndex: Int, doc: GLTFDocument, buffers: [Data]) -> Data? {
        guard let views = doc.bufferViews, bvIndex >= 0, bvIndex < views.count else { return nil }
        let bv = views[bvIndex]
        guard bv.buffer >= 0, bv.buffer < buffers.count else { return nil }
        let buffer = buffers[bv.buffer]
        let offset = bv.byteOffset ?? 0
        let length = bv.byteLength
        guard offset >= 0, length > 0, offset <= buffer.count - length else { return nil }
        return buffer.subdata(in: offset..<(offset + length))
    }

    private static func decodeEmbeddedImages(doc: GLTFDocument, buffers: [Data]) -> [UIImage?] {
        guard let images = doc.images, !images.isEmpty else { return [] }
        return images.map { imgDef in
            if let bvIdx = imgDef.bufferView,
               let imgData = sliceBufferView(bvIdx, doc: doc, buffers: buffers),
               let image = UIImage(data: imgData) {
                return image
            }
            if let uri = imgDef.uri,
               let imgData = decodeDataURI(uri),
               let image = UIImage(data: imgData) {
                return image
            }
            return nil
        }
    }

    private static func buildMaterials(doc: GLTFDocument, images: [UIImage?]) -> [SCNMaterial] {
        guard let materials = doc.materials, !materials.isEmpty else { return [] }

        func resolveTexture(_ info: GLTFTextureInfo?) -> (image: UIImage, wrapS: SCNWrapMode, wrapT: SCNWrapMode)? {
            guard let info,
                  let textures = doc.textures,
                  info.index >= 0, info.index < textures.count else { return nil }
            let tex = textures[info.index]
            guard let srcIdx = tex.source,
                  srcIdx >= 0, srcIdx < images.count,
                  let img = images[srcIdx] else { return nil }

            var wrapS: SCNWrapMode = .repeat
            var wrapT: SCNWrapMode = .repeat
            if let sampIdx = tex.sampler,
               let samplers = doc.samplers,
               sampIdx >= 0, sampIdx < samplers.count {
                wrapS = scnWrapMode(for: samplers[sampIdx].wrapS)
                wrapT = scnWrapMode(for: samplers[sampIdx].wrapT)
            }
            return (img, wrapS, wrapT)
        }

        return materials.map { mDef in
            let mat = SCNMaterial()
            mat.name = mDef.name
            mat.lightingModel = .physicallyBased
            mat.isDoubleSided = mDef.doubleSided ?? false

            let pbr = mDef.pbrMetallicRoughness
            let factor = pbr?.baseColorFactor ?? [1, 1, 1, 1]
            let r = CGFloat(factor.count > 0 ? min(max(factor[0], 0), 1) : 1)
            let g = CGFloat(factor.count > 1 ? min(max(factor[1], 0), 1) : 1)
            let b = CGFloat(factor.count > 2 ? min(max(factor[2], 0), 1) : 1)
            let a = CGFloat(factor.count > 3 ? min(max(factor[3], 0), 1) : 1)
            let factorColor = UIColor(red: r, green: g, blue: b, alpha: a)

            if let baseTex = resolveTexture(pbr?.baseColorTexture) {
                mat.diffuse.contents = baseTex.image
                mat.diffuse.wrapS = baseTex.wrapS
                mat.diffuse.wrapT = baseTex.wrapT
                if r < 0.999 || g < 0.999 || b < 0.999 {
                    mat.multiply.contents = UIColor(red: r, green: g, blue: b, alpha: 1.0)
                }
                if a < 0.999 {
                    mat.transparency = a
                }
            } else {
                mat.diffuse.contents = factorColor
            }

            // Giới hạn nhẹ metalness <= 0.48 để mô hình luôn sáng rõ kiểu MOBA dưới ánh đèn Directional + Ambient (không cần HDR skybox nặng GPU)
            let rawMetallic = pbr?.metallicFactor ?? 0.12
            let rawRoughness = pbr?.roughnessFactor ?? 0.68
            mat.metalness.contents = CGFloat(min(max(rawMetallic, 0.0), 0.48))
            mat.roughness.contents = CGFloat(min(max(rawRoughness, 0.14), 1.0))

            if let normTex = resolveTexture(mDef.normalTexture) {
                mat.normal.contents = normTex.image
                mat.normal.wrapS = normTex.wrapS
                mat.normal.wrapT = normTex.wrapT
            }

            if let emTex = resolveTexture(mDef.emissiveTexture) {
                mat.emission.contents = emTex.image
                mat.emission.wrapS = emTex.wrapS
                mat.emission.wrapT = emTex.wrapT
            } else if let ef = mDef.emissiveFactor, ef.count >= 3,
                      (ef[0] > 0.001 || ef[1] > 0.001 || ef[2] > 0.001) {
                mat.emission.contents = UIColor(
                    red: CGFloat(min(max(ef[0], 0), 1)),
                    green: CGFloat(min(max(ef[1], 0), 1)),
                    blue: CGFloat(min(max(ef[2], 0), 1)),
                    alpha: 1.0
                )
            }

            if let alphaMode = mDef.alphaMode?.uppercased() {
                if alphaMode == "BLEND" {
                    mat.blendMode = .alpha
                    mat.writesToDepthBuffer = false
                }
            }

            return mat
        }
    }

    private static func scnWrapMode(for glWrap: Int?) -> SCNWrapMode {
        switch glWrap {
        case 33071: return .clamp
        case 33648: return .mirror
        default:    return .repeat
        }
    }

    private static func makeDefaultFallbackMaterial() -> SCNMaterial {
        let mat = SCNMaterial()
        mat.lightingModel = .physicallyBased
        mat.diffuse.contents = UIColor(red: 0.82, green: 0.86, blue: 0.92, alpha: 1.0)
        mat.metalness.contents = CGFloat(0.15)
        mat.roughness.contents = CGFloat(0.65)
        return mat
    }

    // MARK: - Mesh & Accessor Decoding

    private static func buildAllMeshes(
        doc: GLTFDocument,
        buffers: [Data],
        materials: [SCNMaterial]
    ) -> [[SCNGeometry]] {
        guard let meshes = doc.meshes, !meshes.isEmpty else { return [] }
        let defaultMat = makeDefaultFallbackMaterial()

        return meshes.map { meshDef in
            guard let primitives = meshDef.primitives else { return [] }
            return primitives.compactMap { prim in
                buildPrimitiveGeometry(
                    prim: prim,
                    doc: doc,
                    buffers: buffers,
                    materials: materials,
                    defaultMaterial: defaultMat
                )
            }
        }
    }

    private static func buildPrimitiveGeometry(
        prim: GLTFPrimitive,
        doc: GLTFDocument,
        buffers: [Data],
        materials: [SCNMaterial],
        defaultMaterial: SCNMaterial
    ) -> SCNGeometry? {
        guard let posAccIndex = prim.attributes["POSITION"],
              let positions = readFloatAccessor(
                index: posAccIndex,
                expectedComponents: 3,
                doc: doc,
                buffers: buffers
              ) else {
            return nil
        }

        let vertexCount = positions.count / 3
        guard vertexCount >= 3, vertexCount <= maxAllowedVertexCount else { return nil }

        let mode = prim.mode ?? 4 // Mặc định 4 = TRIANGLES
        guard mode == 4 || mode == 5 || mode == 1 || mode == 0 else {
            return nil
        }

        // Giải mã mảng chỉ số đỉnh (hoặc tự sinh 0..<vertexCount nếu không dùng indices)
        let rawIndices: [UInt32]
        if let idxAcc = prim.indices {
            guard let parsedIndices = readIndexAccessor(index: idxAcc, doc: doc, buffers: buffers),
                  !parsedIndices.isEmpty else {
                return nil
            }
            rawIndices = parsedIndices
        } else {
            rawIndices = (0..<UInt32(vertexCount)).map { $0 }
        }

        // Lọc an toàn mọi chỉ số vượt biên `vertexCount` để Metal không bao giờ truy cập ngoài vùng đỉnh
        let maxValidIdx = UInt32(vertexCount - 1)
        let safeIndices: [UInt32]
        if mode == 4 {
            let triCount = rawIndices.count / 3
            guard triCount > 0 else { return nil }
            var filtered: [UInt32] = []
            filtered.reserveCapacity(triCount * 3)
            for t in 0..<triCount {
                let i0 = rawIndices[t * 3]
                let i1 = rawIndices[t * 3 + 1]
                let i2 = rawIndices[t * 3 + 2]
                if i0 <= maxValidIdx && i1 <= maxValidIdx && i2 <= maxValidIdx {
                    filtered.append(i0)
                    filtered.append(i1)
                    filtered.append(i2)
                }
            }
            guard filtered.count >= 3 else { return nil }
            safeIndices = filtered
        } else {
            safeIndices = rawIndices.map { min($0, maxValidIdx) }
        }

        // Nguồn đỉnh POSITION
        let posData = positions.withUnsafeBufferPointer { Data(buffer: $0) }
        let vertexSource = SCNGeometrySource(
            data: posData,
            semantic: .vertex,
            vectorCount: vertexCount,
            usesFloatComponents: true,
            componentsPerVector: 3,
            bytesPerComponent: MemoryLayout<Float>.size,
            dataOffset: 0,
            dataStride: MemoryLayout<Float>.size * 3
        )
        var sources: [SCNGeometrySource] = [vertexSource]

        // Nguồn pháp tuyến NORMAL (hoặc tự động tính pháp tuyến mượt cho lưới tam giác nếu file .glb không xuất sẵn)
        let normals: [Float]
        if let normAcc = prim.attributes["NORMAL"],
           let readNorms = readFloatAccessor(index: normAcc, expectedComponents: 3, doc: doc, buffers: buffers),
           readNorms.count == vertexCount * 3 {
            normals = readNorms
        } else if mode == 4 {
            normals = computeSmoothVertexNormals(positions: positions, triangleIndices: safeIndices, vertexCount: vertexCount)
        } else {
            normals = []
        }

        if normals.count == vertexCount * 3 {
            let normData = normals.withUnsafeBufferPointer { Data(buffer: $0) }
            let normalSource = SCNGeometrySource(
                data: normData,
                semantic: .normal,
                vectorCount: vertexCount,
                usesFloatComponents: true,
                componentsPerVector: 3,
                bytesPerComponent: MemoryLayout<Float>.size,
                dataOffset: 0,
                dataStride: MemoryLayout<Float>.size * 3
            )
            sources.append(normalSource)
        }

        // Nguồn tọa độ UV TEXCOORD_0
        if let uvAcc = prim.attributes["TEXCOORD_0"],
           let uvs = readFloatAccessor(index: uvAcc, expectedComponents: 2, doc: doc, buffers: buffers),
           uvs.count == vertexCount * 2 {
            let uvData = uvs.withUnsafeBufferPointer { Data(buffer: $0) }
            let uvSource = SCNGeometrySource(
                data: uvData,
                semantic: .texcoord,
                vectorCount: vertexCount,
                usesFloatComponents: true,
                componentsPerVector: 2,
                bytesPerComponent: MemoryLayout<Float>.size,
                dataOffset: 0,
                dataStride: MemoryLayout<Float>.size * 2
            )
            sources.append(uvSource)
        }

        // Nguồn màu đỉnh COLOR_0 (VEC3 hoặc VEC4 — rất phổ biến ở các model low-poly Blender/Blockbench)
        if let colAcc = prim.attributes["COLOR_0"],
           let accessors = doc.accessors,
           colAcc >= 0, colAcc < accessors.count {
            let colType = accessors[colAcc].type
            let compCount = (colType == "VEC4") ? 4 : ((colType == "VEC3") ? 3 : 0)
            if compCount > 0,
               let rawColors = readFloatAccessor(index: colAcc, expectedComponents: compCount, doc: doc, buffers: buffers),
               rawColors.count == vertexCount * compCount {
                let rgbaColors: [Float]
                if compCount == 4 {
                    rgbaColors = rawColors
                } else {
                    var expanded: [Float] = []
                    expanded.reserveCapacity(vertexCount * 4)
                    for v in 0..<vertexCount {
                        expanded.append(rawColors[v * 3])
                        expanded.append(rawColors[v * 3 + 1])
                        expanded.append(rawColors[v * 3 + 2])
                        expanded.append(1.0)
                    }
                    rgbaColors = expanded
                }
                let colData = rgbaColors.withUnsafeBufferPointer { Data(buffer: $0) }
                let colorSource = SCNGeometrySource(
                    data: colData,
                    semantic: .color,
                    vectorCount: vertexCount,
                    usesFloatComponents: true,
                    componentsPerVector: 4,
                    bytesPerComponent: MemoryLayout<Float>.size,
                    dataOffset: 0,
                    dataStride: MemoryLayout<Float>.size * 4
                )
                sources.append(colorSource)
            }
        }

        // Tạo SCNGeometryElement (dùng UInt16 nếu số đỉnh <= 65535 để tối ưu băng thông GPU Metal, ngược lại dùng UInt32)
        let primitiveType: SCNGeometryPrimitiveType
        let primitiveCount: Int
        switch mode {
        case 4:
            primitiveType = .triangles
            primitiveCount = safeIndices.count / 3
        case 5:
            primitiveType = .triangleStrip
            primitiveCount = max(0, safeIndices.count - 2)
        case 1:
            primitiveType = .line
            primitiveCount = safeIndices.count / 2
        default:
            primitiveType = .point
            primitiveCount = safeIndices.count
        }
        guard primitiveCount > 0 else { return nil }

        let element: SCNGeometryElement
        if vertexCount <= Int(UInt16.max) {
            let u16 = safeIndices.map { UInt16(truncatingIfNeeded: $0) }
            let idxData = u16.withUnsafeBufferPointer { Data(buffer: $0) }
            element = SCNGeometryElement(
                data: idxData,
                primitiveType: primitiveType,
                primitiveCount: primitiveCount,
                bytesPerIndex: MemoryLayout<UInt16>.size
            )
        } else {
            let idxData = safeIndices.withUnsafeBufferPointer { Data(buffer: $0) }
            element = SCNGeometryElement(
                data: idxData,
                primitiveType: primitiveType,
                primitiveCount: primitiveCount,
                bytesPerIndex: MemoryLayout<UInt32>.size
            )
        }

        let geometry = SCNGeometry(sources: sources, elements: [element])
        if let matIdx = prim.material, matIdx >= 0, matIdx < materials.count {
            geometry.materials = [materials[matIdx]]
        } else {
            geometry.materials = [defaultMaterial]
        }
        return geometry
    }

    private static func computeSmoothVertexNormals(
        positions: [Float],
        triangleIndices: [UInt32],
        vertexCount: Int
    ) -> [Float] {
        var accum = [SIMD3<Float>](repeating: .zero, count: vertexCount)
        let triCount = triangleIndices.count / 3

        for t in 0..<triCount {
            let i0 = Int(triangleIndices[t * 3])
            let i1 = Int(triangleIndices[t * 3 + 1])
            let i2 = Int(triangleIndices[t * 3 + 2])

            let p0 = SIMD3<Float>(positions[i0 * 3], positions[i0 * 3 + 1], positions[i0 * 3 + 2])
            let p1 = SIMD3<Float>(positions[i1 * 3], positions[i1 * 3 + 1], positions[i1 * 3 + 2])
            let p2 = SIMD3<Float>(positions[i2 * 3], positions[i2 * 3 + 1], positions[i2 * 3 + 2])

            let faceNormal = simd_cross(p1 - p0, p2 - p0)
            if faceNormal.x.isFinite && faceNormal.y.isFinite && faceNormal.z.isFinite {
                accum[i0] += faceNormal
                accum[i1] += faceNormal
                accum[i2] += faceNormal
            }
        }

        var out = [Float]()
        out.reserveCapacity(vertexCount * 3)
        for v in 0..<vertexCount {
            let n = accum[v]
            let lenSq = simd_length_squared(n)
            let unit = (lenSq > 1e-10) ? (n / sqrt(lenSq)) : SIMD3<Float>(0, 1, 0)
            out.append(unit.x)
            out.append(unit.y)
            out.append(unit.z)
        }
        return out
    }

    private static func componentCount(for gltfType: String) -> Int? {
        switch gltfType {
        case "SCALAR": return 1
        case "VEC2":   return 2
        case "VEC3":   return 3
        case "VEC4":   return 4
        case "MAT4":   return 16
        default:       return nil
        }
    }

    private static func byteSize(for componentType: Int) -> Int? {
        switch componentType {
        case 5120, 5121: return 1 // BYTE, UNSIGNED_BYTE
        case 5122, 5123: return 2 // SHORT, UNSIGNED_SHORT
        case 5125, 5126: return 4 // UNSIGNED_INT, FLOAT
        default:         return nil
        }
    }

    private static func readFloatAccessor(
        index: Int,
        expectedComponents: Int,
        doc: GLTFDocument,
        buffers: [Data]
    ) -> [Float]? {
        guard let accessors = doc.accessors,
              index >= 0, index < accessors.count else { return nil }
        let acc = accessors[index]
        guard acc.count > 0, acc.count <= maxAllowedVertexCount * 3,
              let comps = componentCount(for: acc.type),
              comps == expectedComponents,
              let compBytes = byteSize(for: acc.componentType) else {
            return nil
        }

        // Nếu accessor không gắn bufferView (sparse trống), trả về mảng 0 an toàn
        guard let bvIdx = acc.bufferView,
              let views = doc.bufferViews,
              bvIdx >= 0, bvIdx < views.count else {
            return [Float](repeating: 0.0, count: acc.count * comps)
        }

        let bv = views[bvIdx]
        guard bv.buffer >= 0, bv.buffer < buffers.count else { return nil }
        let buffer = buffers[bv.buffer]

        let bvOffset = bv.byteOffset ?? 0
        let accOffset = acc.byteOffset ?? 0
        let elemSize = comps * compBytes
        let stride = bv.byteStride ?? elemSize

        guard bvOffset >= 0, accOffset >= 0, bv.byteLength >= elemSize,
              stride >= elemSize,
              bvOffset <= buffer.count - bv.byteLength else {
            return nil
        }

        let lastElemRelOffset = (acc.count - 1) * stride + accOffset
        guard lastElemRelOffset >= 0,
              lastElemRelOffset <= bv.byteLength - elemSize else {
            return nil
        }

        let baseStart = bvOffset + accOffset
        let isNormalized = acc.normalized ?? false

        return buffer.withUnsafeBytes { rawBuf -> [Float]? in
            let reader = SafeBinaryView(base: rawBuf)
            var values: [Float] = []
            values.reserveCapacity(acc.count * comps)

            for i in 0..<acc.count {
                let itemOffset = baseStart + i * stride
                for c in 0..<comps {
                    let cOffset = itemOffset + c * compBytes
                    let fVal: Float?
                    switch acc.componentType {
                    case 5126: // FLOAT
                        fVal = reader.readFloat32LE(at: cOffset)
                    case 5121: // UNSIGNED_BYTE
                        if let u = reader.readUInt8(at: cOffset) {
                            fVal = isNormalized ? (Float(u) / 255.0) : Float(u)
                        } else { fVal = nil }
                    case 5120: // BYTE
                        if let s = reader.readInt8(at: cOffset) {
                            fVal = isNormalized ? max(Float(s) / 127.0, -1.0) : Float(s)
                        } else { fVal = nil }
                    case 5123: // UNSIGNED_SHORT
                        if let u = reader.readUInt16LE(at: cOffset) {
                            fVal = isNormalized ? (Float(u) / 65535.0) : Float(u)
                        } else { fVal = nil }
                    case 5122: // SHORT
                        if let s = reader.readInt16LE(at: cOffset) {
                            fVal = isNormalized ? max(Float(s) / 32767.0, -1.0) : Float(s)
                        } else { fVal = nil }
                    case 5125: // UNSIGNED_INT
                        if let u = reader.readUInt32LE(at: cOffset) {
                            fVal = Float(u)
                        } else { fVal = nil }
                    default:
                        fVal = nil
                    }
                    guard let unwrapped = fVal else { return nil }
                    values.append(unwrapped)
                }
            }
            return values
        }
    }

    private static func readIndexAccessor(
        index: Int,
        doc: GLTFDocument,
        buffers: [Data]
    ) -> [UInt32]? {
        guard let accessors = doc.accessors,
              index >= 0, index < accessors.count else { return nil }
        let acc = accessors[index]
        guard acc.type == "SCALAR",
              acc.count > 0, acc.count <= maxAllowedVertexCount * 6,
              let compBytes = byteSize(for: acc.componentType),
              (acc.componentType == 5121 || acc.componentType == 5123 || acc.componentType == 5125),
              let bvIdx = acc.bufferView,
              let views = doc.bufferViews,
              bvIdx >= 0, bvIdx < views.count else {
            return nil
        }

        let bv = views[bvIdx]
        guard bv.buffer >= 0, bv.buffer < buffers.count else { return nil }
        let buffer = buffers[bv.buffer]

        let bvOffset = bv.byteOffset ?? 0
        let accOffset = acc.byteOffset ?? 0
        let stride = bv.byteStride ?? compBytes

        guard bvOffset >= 0, accOffset >= 0, bv.byteLength >= compBytes,
              stride >= compBytes,
              bvOffset <= buffer.count - bv.byteLength else {
            return nil
        }

        let lastRel = (acc.count - 1) * stride + accOffset
        guard lastRel >= 0, lastRel <= bv.byteLength - compBytes else { return nil }
        let baseStart = bvOffset + accOffset

        return buffer.withUnsafeBytes { rawBuf -> [UInt32]? in
            let reader = SafeBinaryView(base: rawBuf)
            var out: [UInt32] = []
            out.reserveCapacity(acc.count)

            for i in 0..<acc.count {
                let off = baseStart + i * stride
                switch acc.componentType {
                case 5121:
                    guard let v = reader.readUInt8(at: off) else { return nil }
                    out.append(UInt32(v))
                case 5123:
                    guard let v = reader.readUInt16LE(at: off) else { return nil }
                    out.append(UInt32(v))
                case 5125:
                    guard let v = reader.readUInt32LE(at: off) else { return nil }
                    out.append(v)
                default:
                    return nil
                }
            }
            return out
        }
    }

    // MARK: - glTF Node Transform Animation Extraction

    private static func extractAnimations(doc: GLTFDocument, buffers: [Data]) -> [ExtractedAnimationClip] {
        guard let gltfAnims = doc.animations, !gltfAnims.isEmpty else { return [] }
        var clips: [ExtractedAnimationClip] = []

        for (animIdx, gAnim) in gltfAnims.enumerated() {
            guard let channels = gAnim.channels,
                  let samplers = gAnim.samplers,
                  !channels.isEmpty, !samplers.isEmpty else { continue }

            var builtChannels: [ExtractedNodeChannelAnimation] = []
            var clipMaxDuration: TimeInterval = 0.0

            for ch in channels {
                guard let targetNodeIdx = ch.target.node,
                      ch.sampler >= 0, ch.sampler < samplers.count else { continue }
                let sampler = samplers[ch.sampler]

                guard let timestamps = readFloatAccessor(
                    index: sampler.input,
                    expectedComponents: 1,
                    doc: doc,
                    buffers: buffers
                ), !timestamps.isEmpty else {
                    continue
                }

                let minTime = max(0.0, timestamps.first ?? 0.0)
                let maxTime = max(minTime + 0.001, timestamps.last ?? 0.001)
                let duration = TimeInterval(maxTime)
                let keyCount = timestamps.count
                let isCubic = (sampler.interpolation?.uppercased() == "CUBICSPLINE")
                let isStep = (sampler.interpolation?.uppercased() == "STEP")

                let normalizedKeyTimes: [NSNumber] = timestamps.map { t in
                    let norm = min(max(Double(t) / duration, 0.0), 1.0)
                    return NSNumber(value: norm)
                }

                let targetName = "__gltf_n\(targetNodeIdx)"
                let path = ch.target.path

                if path == "translation" || path == "scale" {
                    guard let rawOut = readFloatAccessor(
                        index: sampler.output,
                        expectedComponents: 3,
                        doc: doc,
                        buffers: buffers
                    ) else { continue }

                    let expectedFloats = isCubic ? (keyCount * 9) : (keyCount * 3)
                    guard rawOut.count >= expectedFloats else { continue }

                    var values: [NSValue] = []
                    values.reserveCapacity(keyCount)
                    for k in 0..<keyCount {
                        let base = isCubic ? (k * 9 + 3) : (k * 3)
                        let vec = SCNVector3(rawOut[base], rawOut[base + 1], rawOut[base + 2])
                        values.append(NSValue(scnVector3: vec))
                    }

                    let keyPath = (path == "translation") ? "position" : "scale"
                    let kf = CAKeyframeAnimation(keyPath: keyPath)
                    kf.keyTimes = normalizedKeyTimes
                    kf.values = values
                    kf.duration = duration
                    kf.calculationMode = isStep ? .discrete : .linear
                    clipMaxDuration = max(clipMaxDuration, duration)

                    builtChannels.append(
                        ExtractedNodeChannelAnimation(
                            targetNodeName: targetName,
                            channelKey: keyPath,
                            animation: kf
                        )
                    )
                } else if path == "rotation" {
                    guard let rawOut = readFloatAccessor(
                        index: sampler.output,
                        expectedComponents: 4,
                        doc: doc,
                        buffers: buffers
                    ) else { continue }

                    let expectedFloats = isCubic ? (keyCount * 12) : (keyCount * 4)
                    guard rawOut.count >= expectedFloats else { continue }

                    var values: [NSValue] = []
                    values.reserveCapacity(keyCount)
                    for k in 0..<keyCount {
                        let base = isCubic ? (k * 12 + 4) : (k * 4)
                        var q = SIMD4<Float>(rawOut[base], rawOut[base + 1], rawOut[base + 2], rawOut[base + 3])
                        let lenSq = simd_length_squared(q)
                        if lenSq > 1e-8 { q /= sqrt(lenSq) } else { q = SIMD4<Float>(0, 0, 0, 1) }
                        values.append(NSValue(scnVector4: SCNVector4(q.x, q.y, q.z, q.w)))
                    }

                    let kf = CAKeyframeAnimation(keyPath: "orientation")
                    kf.keyTimes = normalizedKeyTimes
                    kf.values = values
                    kf.duration = duration
                    kf.calculationMode = isStep ? .discrete : .linear
                    clipMaxDuration = max(clipMaxDuration, duration)

                    builtChannels.append(
                        ExtractedNodeChannelAnimation(
                            targetNodeName: targetName,
                            channelKey: "orientation",
                            animation: kf
                        )
                    )
                }
            }

            if !builtChannels.isEmpty {
                let clipName: String
                if let rawName = gAnim.name, !rawName.isEmpty {
                    clipName = rawName
                } else {
                    clipName = "clip_\(animIdx)"
                }
                clips.append(
                    ExtractedAnimationClip(
                        name: clipName,
                        duration: max(0.05, clipMaxDuration),
                        channels: builtChannels
                    )
                )
            }
        }

        return clips
    }
}

// MARK: - Stylized 1.80m Articulated Fallback Hero Builder

/// Bộ dựng mô hình nhân vật 3D Stylized Low-Poly tích hợp sẵn (~360 đa giác, có khớp hông/vai/đầu/áo choàng)
/// được chuẩn hóa chính xác chiều cao `1.80m`, chân chạm `y = 0.0`, mặt hướng về `+Z` cho toàn bộ 4 tướng người chơi & 16 tướng địch.
enum ProceduralMOBAChampionBuilder {
    static func buildArticulatedChampion(
        archetype: HeroVisualArchetype,
        primaryColor: UIColor,
        secondaryColor: UIColor,
        isEnemyPhantom: Bool
    ) -> SCNNode {
        let root = SCNNode()
        root.name = isEnemyPhantom ? "fallback_enemy_1m8" : "fallback_hero_1m8"

        let armorMat = SCNMaterial()
        armorMat.lightingModel = .physicallyBased
        armorMat.diffuse.contents = secondaryColor
        armorMat.metalness.contents = CGFloat(0.35)
        armorMat.roughness.contents = CGFloat(0.45)

        let accentMat = SCNMaterial()
        accentMat.lightingModel = .physicallyBased
        accentMat.diffuse.contents = primaryColor
        accentMat.emission.contents = primaryColor.withAlphaComponent(0.34)
        accentMat.metalness.contents = CGFloat(0.25)
        accentMat.roughness.contents = CGFloat(0.42)

        let glowMat = SCNMaterial()
        glowMat.lightingModel = .constant
        glowMat.diffuse.contents = primaryColor

        let skinMat = SCNMaterial()
        skinMat.lightingModel = .physicallyBased
        skinMat.diffuse.contents = UIColor(red: 0.94, green: 0.81, blue: 0.71, alpha: 1.0)
        skinMat.roughness.contents = CGFloat(0.75)

        let goldMat = SCNMaterial()
        goldMat.lightingModel = .physicallyBased
        goldMat.diffuse.contents = UIColor(red: 0.96, green: 0.80, blue: 0.30, alpha: 1.0)
        goldMat.metalness.contents = CGFloat(0.45)
        goldMat.roughness.contents = CGFloat(0.32)

        // 1. Hai chân có khớp xoay tại hông (y = 0.84m), mũi ủng hướng về +Z, đế giày chạm y = 0.0
        let thighGeo = SCNCapsule(capRadius: 0.078, height: 0.46)
        thighGeo.radialSegmentCount = 10
        thighGeo.materials = [armorMat]

        let shinGeo = SCNCapsule(capRadius: 0.072, height: 0.46)
        shinGeo.radialSegmentCount = 10
        shinGeo.materials = [armorMat]

        let bootToeGeo = SCNBox(width: 0.14, height: 0.09, length: 0.24, chamferRadius: 0.035)
        bootToeGeo.materials = [accentMat]

        for (isLeft, sideX) in [(true, Float(-0.135)), (false, Float(0.135))] {
            let hipJoint = SCNNode()
            hipJoint.name = isLeft ? "__proc_leg_l" : "__proc_leg_r"
            hipJoint.position = SCNVector3(sideX, 0.84, 0)

            let thigh = SCNNode(geometry: thighGeo)
            thigh.position = SCNVector3(0, -0.20, 0)
            hipJoint.addChildNode(thigh)

            let shin = SCNNode(geometry: shinGeo)
            shin.position = SCNVector3(0, -0.58, 0)
            hipJoint.addChildNode(shin)

            let boot = SCNNode(geometry: bootToeGeo)
            boot.position = SCNVector3(0, -0.795, 0.045)
            hipJoint.addChildNode(boot)

            root.addChildNode(hipJoint)
        }

        // 2. Thân trên có khớp xoay tại thắt lưng (y = 0.86m)
        let waistPivot = SCNNode()
        waistPivot.name = "__proc_torso"
        waistPivot.position = SCNVector3(0, 0.86, 0)
        root.addChildNode(waistPivot)

        let beltGeo = SCNCylinder(radius: 0.165, height: 0.11)
        beltGeo.radialSegmentCount = 12
        beltGeo.materials = [goldMat]
        let beltNode = SCNNode(geometry: beltGeo)
        beltNode.position = SCNVector3(0, 0.03, 0)
        waistPivot.addChildNode(beltNode)

        let chestGeo = SCNCone(topRadius: 0.255, bottomRadius: 0.155, height: 0.52)
        chestGeo.radialSegmentCount = 12
        chestGeo.materials = [armorMat]
        let chestNode = SCNNode(geometry: chestGeo)
        chestNode.position = SCNVector3(0, 0.30, 0)
        waistPivot.addChildNode(chestNode)

        // Lõi ngọc năng lượng trước ngực (+Z là mặt trước nhân vật)
        let coreGeo = SCNSphere(radius: 0.072)
        coreGeo.segmentCount = 10
        coreGeo.materials = [glowMat]
        let coreNode = SCNNode(geometry: coreGeo)
        coreNode.position = SCNVector3(0, 0.36, 0.20)
        waistPivot.addChildNode(coreNode)

        // 3. Áo choàng chiến đấu gắn khớp vai sau lưng (-Z)
        let capePivot = SCNNode()
        capePivot.name = "__proc_cape"
        capePivot.position = SCNVector3(0, 0.50, -0.16)
        capePivot.eulerAngles.x = 0.16
        let capeGeo = SCNBox(width: 0.44, height: 0.78, length: 0.035, chamferRadius: 0.015)
        capeGeo.materials = [accentMat]
        let capeMesh = SCNNode(geometry: capeGeo)
        capeMesh.position = SCNVector3(0, -0.38, -0.04)
        capePivot.addChildNode(capeMesh)
        waistPivot.addChildNode(capePivot)

        // 4. Hai cánh tay khớp vai trái / phải + vũ khí đặc trưng hướng về +Z
        let pauldronGeo = SCNSphere(radius: 0.125)
        pauldronGeo.segmentCount = 10
        pauldronGeo.materials = [accentMat]

        let armGeo = SCNCapsule(capRadius: 0.062, height: 0.48)
        armGeo.radialSegmentCount = 8
        armGeo.materials = [armorMat]

        let armL = SCNNode()
        armL.name = "__proc_arm_l"
        armL.position = SCNVector3(-0.30, 0.48, 0)
        armL.addChildNode(SCNNode(geometry: pauldronGeo))
        let forearmL = SCNNode(geometry: armGeo)
        forearmL.position = SCNVector3(-0.03, -0.20, 0.06)
        forearmL.eulerAngles.x = -0.25
        armL.addChildNode(forearmL)
        waistPivot.addChildNode(armL)

        let armR = SCNNode()
        armR.name = "__proc_arm_r"
        armR.position = SCNVector3(0.30, 0.48, 0)
        armR.addChildNode(SCNNode(geometry: pauldronGeo))
        let forearmR = SCNNode(geometry: armGeo)
        forearmR.position = SCNVector3(0.03, -0.20, 0.06)
        forearmR.eulerAngles.x = -0.25
        armR.addChildNode(forearmR)
        waistPivot.addChildNode(armR)

        // 5. Đầu & mặt nạ phát sáng hướng +Z (đỉnh đầu + phụ kiện đạt tổng ~1.80m)
        let headPivot = SCNNode()
        headPivot.name = "__proc_head"
        headPivot.position = SCNVector3(0, 0.58, 0.01)
        waistPivot.addChildNode(headPivot)

        let headGeo = SCNSphere(radius: 0.175)
        headGeo.segmentCount = 14
        let usesHelmetFace = (archetype == .twinCyberBlades || archetype == .hornedChainArmor || archetype == .darkHornedMask)
        headGeo.materials = [usesHelmetFace ? armorMat : skinMat]
        let headMesh = SCNNode(geometry: headGeo)
        headMesh.position = SCNVector3(0, 0.16, 0.01)
        headPivot.addChildNode(headMesh)

        let visorGeo = SCNBox(width: 0.22, height: 0.055, length: 0.08, chamferRadius: 0.02)
        visorGeo.materials = [glowMat]
        let visorNode = SCNNode(geometry: visorGeo)
        visorNode.position = SCNVector3(0, 0.17, 0.155)
        headPivot.addChildNode(visorNode)

        attachArchetypeWeaponsAndCrest(
            archetype: archetype,
            waistPivot: waistPivot,
            headPivot: headPivot,
            armL: armL,
            armR: armR,
            glowMat: glowMat,
            goldMat: goldMat,
            armorMat: armorMat
        )

        return root
    }

    private static func attachArchetypeWeaponsAndCrest(
        archetype: HeroVisualArchetype,
        waistPivot: SCNNode,
        headPivot: SCNNode,
        armL: SCNNode,
        armR: SCNNode,
        glowMat: SCNMaterial,
        goldMat: SCNMaterial,
        armorMat: SCNMaterial
    ) {
        switch archetype {
        case .twinCyberBlades: // Nakroth: Song đao ánh sáng hai tay + cặp sừng chữ V
            let bladeGeo = SCNBox(width: 0.055, height: 0.08, length: 0.82, chamferRadius: 0.02)
            bladeGeo.materials = [glowMat]
            let bL = SCNNode(geometry: bladeGeo)
            bL.position = SCNVector3(-0.05, -0.34, 0.34)
            armL.addChildNode(bL)
            let bR = SCNNode(geometry: bladeGeo)
            bR.position = SCNVector3(0.05, -0.34, 0.34)
            armR.addChildNode(bR)

            let hornGeo = SCNCone(topRadius: 0, bottomRadius: 0.048, height: 0.26)
            hornGeo.materials = [glowMat]
            for side in [Float(-0.13), Float(0.13)] {
                let h = SCNNode(geometry: hornGeo)
                h.position = SCNVector3(side, 0.34, 0.04)
                h.eulerAngles.z = side < 0 ? 0.36 : -0.36
                headPivot.addChildNode(h)
            }

        case .twinPistolBeret: // Violet: Song súng hoàng kim + mũ nồi xạ thủ
            let beretGeo = SCNSphere(radius: 0.19)
            beretGeo.segmentCount = 12
            beretGeo.materials = [glowMat]
            let beret = SCNNode(geometry: beretGeo)
            beret.scale = SCNVector3(1.06, 0.48, 1.06)
            beret.position = SCNVector3(0.025, 0.31, 0.01)
            headPivot.addChildNode(beret)

            let gunGeo = SCNBox(width: 0.075, height: 0.11, length: 0.44, chamferRadius: 0.02)
            gunGeo.materials = [goldMat]
            let gL = SCNNode(geometry: gunGeo)
            gL.position = SCNVector3(-0.03, -0.30, 0.28)
            armL.addChildNode(gL)
            let gR = SCNNode(geometry: gunGeo)
            gR.position = SCNVector3(0.03, -0.30, 0.28)
            armR.addChildNode(gR)

        case .ninjaShurikenScarf: // Hayate: Đại phi tiêu 4 cánh sau lưng + mũ trùm ninja
            let barGeo = SCNBox(width: 0.80, height: 0.08, length: 0.04, chamferRadius: 0.01)
            barGeo.materials = [glowMat]
            for angle in [Float.pi * 0.25, -Float.pi * 0.25] {
                let blade = SCNNode(geometry: barGeo)
                blade.position = SCNVector3(0, 0.38, -0.24)
                blade.eulerAngles.z = angle
                waistPivot.addChildNode(blade)
            }
            let crestGeo = SCNCone(topRadius: 0.02, bottomRadius: 0.14, height: 0.16)
            crestGeo.materials = [armorMat]
            let crest = SCNNode(geometry: crestGeo)
            crest.position = SCNVector3(0, 0.34, 0)
            headPivot.addChildNode(crest)

        case .angelGoldenWings, .fairyButterfly: // Lauriel & Krixi: Đôi cánh thiên sứ / cánh bướm phát sáng
            let wingGeo = SCNBox(width: 0.58, height: 0.72, length: 0.04, chamferRadius: 0.02)
            wingGeo.materials = [archetype == .angelGoldenWings ? goldMat : glowMat]
            for side in [Float(-1), Float(1)] {
                let wing = SCNNode(geometry: wingGeo)
                wing.position = SCNVector3(side * 0.36, 0.38, -0.20)
                wing.eulerAngles = SCNVector3(0.14, side * -0.42, side * -0.24)
                waistPivot.addChildNode(wing)
            }
            let tiaraGeo = SCNCone(topRadius: 0.12, bottomRadius: 0.09, height: 0.16)
            tiaraGeo.radialSegmentCount = 6
            tiaraGeo.materials = [goldMat]
            let tiara = SCNNode(geometry: tiaraGeo)
            tiara.position = SCNVector3(0, 0.34, 0.02)
            headPivot.addChildNode(tiara)

        case .hoodedSniperVisor: // Elsu: Súng bắn tỉa dài gắn tay phải hướng +Z
            let rifleGeo = SCNCylinder(radius: 0.045, height: 1.08)
            rifleGeo.radialSegmentCount = 8
            rifleGeo.materials = [armorMat]
            let rifle = SCNNode(geometry: rifleGeo)
            rifle.eulerAngles.x = .pi * 0.5
            rifle.position = SCNVector3(0.02, -0.26, 0.46)
            armR.addChildNode(rifle)

            let hoodFin = SCNCone(topRadius: 0.02, bottomRadius: 0.15, height: 0.17)
            hoodFin.materials = [armorMat]
            let finNode = SCNNode(geometry: hoodFin)
            finNode.position = SCNVector3(0, 0.34, -0.02)
            headPivot.addChildNode(finNode)

        case .hornedChainArmor: // Grakk: Cặp sừng hoàng kim + móc xích ma quái tay phải
            let hornGeo = SCNCone(topRadius: 0, bottomRadius: 0.072, height: 0.32)
            hornGeo.materials = [goldMat]
            for side in [Float(-0.17), Float(0.17)] {
                let h = SCNNode(geometry: hornGeo)
                h.position = SCNVector3(side, 0.33, 0.02)
                h.eulerAngles.z = side < 0 ? 0.52 : -0.52
                headPivot.addChildNode(h)
            }
            let hookGeo = SCNTorus(ringRadius: 0.16, pipeRadius: 0.042)
            hookGeo.materials = [glowMat]
            let hookNode = SCNNode(geometry: hookGeo)
            hookNode.position = SCNVector3(0.04, -0.32, 0.28)
            armR.addChildNode(hookNode)

        case .solarArcherHalo, .astrolabeRingMage, .divineBlindfoldHalo: // Yorn, Dirak, Ilumia: Vòng thần quang
            let haloGeo = SCNTorus(ringRadius: 0.42, pipeRadius: 0.034)
            haloGeo.ringSegmentCount = 18
            haloGeo.pipeSegmentCount = 6
            haloGeo.materials = [goldMat]
            let halo = SCNNode(geometry: haloGeo)
            halo.eulerAngles.x = .pi * 0.5
            halo.position = SCNVector3(0, 0.44, -0.20)
            waistPivot.addChildNode(halo)

        default: // Các pháp sư / sát thủ còn lại: Cầu năng lượng tay phải + vương miện ma thuật
            let orbGeo = SCNSphere(radius: 0.115)
            orbGeo.segmentCount = 10
            orbGeo.materials = [glowMat]
            let orb = SCNNode(geometry: orbGeo)
            orb.position = SCNVector3(0.05, -0.26, 0.28)
            armR.addChildNode(orb)

            let crownGeo = SCNCone(topRadius: 0.135, bottomRadius: 0.095, height: 0.17)
            crownGeo.radialSegmentCount = 6
            crownGeo.materials = [goldMat]
            let crown = SCNNode(geometry: crownGeo)
            crown.position = SCNVector3(0, 0.34, 0.02)
            headPivot.addChildNode(crown)
        }
    }
}
