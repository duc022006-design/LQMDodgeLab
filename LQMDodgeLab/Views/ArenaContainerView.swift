import SwiftUI
import SceneKit

/// Container Đấu Trường 3D (Tỷ lệ thực 1:1m): Gắn SCNView (Metal 3D) + Lớp cảm ứng MOBA UIKit + Thanh HUD trực tiếp.
struct ArenaContainerView: View {
    let mode: GameMode
    let onExitToHome: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var settings: PerformanceSettings
    @EnvironmentObject private var thermal: ThermalManager

    @StateObject private var hud = ArenaHUDState()
    @State private var controllerHolder = Arena3DBox()

    private var shouldPauseGPU: Bool {
        hud.isPausedByUser || hud.gameOverSummary != nil || scenePhase != .active
    }

    var body: some View {
        ZStack {
            OptimizedSCNViewRepresentable(
                mode: mode,
                hudState: hud,
                box: controllerHolder,
                targetFPS: thermal.effectiveTargetFPS,
                enableMSAA: thermal.allowSecondaryEffects && settings.thermalProfile != .ecoCool,
                isPaused: shouldPauseGPU,
                joystickStyle: settings.joystickStyle,
                oledPureDark: settings.oledPureDark,
                softShadowsEnabled: settings.softShadowsEnabled,
                bootsSpeedEnabled: settings.bootsSpeedEnabled,
                cameraPreset: settings.cameraPreset,
                playableHeroID: settings.selectedPlayableHeroID
            )
            .ignoresSafeArea()

            // Thanh HUD phía trên (Avatar tướng người chơi + Máu MOBA + Điểm + Callout tướng địch + Giày + Đổi góc 3D)
            VStack {
                HStack(spacing: 8) {
                    // Avatar Tướng người chơi + Thanh máu MOBA 1000 HP (3 nấc sinh mệnh)
                    HStack(spacing: 7) {
                        HeroAvatarView(
                            image: HeroAvatarRenderer.shared.avatar(for: settings.selectedPlayableHero, size: 64),
                            size: 28
                        )

                        if hud.infiniteHP {
                            Image(systemName: "infinity")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(Color(red: 0.35, green: 0.92, blue: 1.0))
                        } else {
                            let lifePips = hud.remainingLifePips
                            ForEach(0..<3, id: \.self) { idx in
                                Image(systemName: idx < lifePips ? "heart.fill" : "heart")
                                    .font(.system(size: 12))
                                    .foregroundColor(
                                        idx < lifePips
                                            ? (lifePips == 1 ? Color(red: 1.0, green: 0.30, blue: 0.32) : Color(red: 0.24, green: 0.92, blue: 0.48))
                                            : Color.white.opacity(0.25)
                                    )
                            }
                            Text("\(hud.hp)")
                                .font(.system(size: 11, weight: .heavy, design: .monospaced))
                                .foregroundColor(lifePips == 1 ? Color(red: 1.0, green: 0.42, blue: 0.42) : .white)
                        }
                    }
                    .padding(.leading, 5)
                    .padding(.trailing, 10)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.66))
                    .clipShape(Capsule())

                    // Điểm & Thời gian & Wave
                    HStack(spacing: 10) {
                        Label("\(hud.score)", systemImage: "star.fill")
                            .foregroundColor(Color(red: 1.0, green: 0.84, blue: 0.25))
                        Label("\(hud.elapsedSeconds)s", systemImage: "timer")
                            .foregroundColor(.white)
                        Text("Sóng \(hud.waveLevel)")
                            .foregroundColor(Color(red: 0.35, green: 0.90, blue: 1.0))
                    }
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.66))
                    .clipShape(Capsule())

                    // Thông báo Né sát nút / Trúng chiêu kèm Avatar chân dung Tướng Địch!
                    if !hud.calloutText.isEmpty {
                        HStack(spacing: 6) {
                            if let enemy = hud.activeEnemyBanner {
                                HeroAvatarView(
                                    image: HeroAvatarRenderer.shared.avatar(for: enemy, size: 56),
                                    size: 24
                                )
                            }
                            Text(hud.calloutText)
                                .font(.system(size: 11.5, weight: .heavy))
                                .foregroundColor(Color(red: 1.0, green: 0.90, blue: 0.35))
                                .lineLimit(1)
                        }
                        .padding(.leading, hud.activeEnemyBanner != nil ? 4 : 10)
                        .padding(.trailing, 10)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.72))
                        .clipShape(Capsule())
                    }

                    Spacer()

                    // Nút bật/tắt nhanh Giày Tốc Chạy (5.35 m/s <-> 6.20 m/s) ngay trong trận
                    Button {
                        settings.bootsSpeedEnabled.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: settings.bootsSpeedEnabled ? "hare.fill" : "figure.run")
                                .font(.system(size: 10.5))
                            Text(settings.bootsSpeedEnabled ? "6.2m/s" : "5.35m/s")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                        }
                        .foregroundColor(
                            settings.bootsSpeedEnabled
                                ? Color(red: 0.24, green: 0.95, blue: 0.62)
                                : Color.white.opacity(0.78)
                        )
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.66))
                        .overlay(
                            Capsule().stroke(
                                settings.bootsSpeedEnabled
                                    ? Color(red: 0.24, green: 0.95, blue: 0.62).opacity(0.55)
                                    : Color.clear,
                                lineWidth: 1
                            )
                        )
                        .clipShape(Capsule())
                    }

                    // Nút đổi nhanh Góc nhìn Camera 3D 1:1m ngay trong trận (54° Chuẩn LQM / 56° Góc Rộng)
                    Button {
                        settings.cameraPreset = (settings.cameraPreset == .mobaStandard) ? .tacticalHigh : .mobaStandard
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "video.fill")
                                .font(.system(size: 10.5))
                            Text(settings.cameraPreset == .mobaStandard ? "3D 54°" : "3D 56°")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                        }
                        .foregroundColor(Color(red: 0.35, green: 0.92, blue: 1.0))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.66))
                        .clipShape(Capsule())
                    }

                    if settings.showThermalBadge {
                        ThermalStatusPill(
                            level: thermal.thermalLevel,
                            fps: thermal.effectiveTargetFPS,
                            lowPower: thermal.isLowPowerMode
                        )
                    }

                    Button {
                        hud.isPausedByUser = true
                        controllerHolder.controller?.setExternallyPaused(true)
                    } label: {
                        Image(systemName: "pause.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 34, height: 34)
                            .background(Color.black.opacity(0.68))
                            .clipShape(Circle())
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)

                Spacer()
            }

            // Màn hình Tạm dừng (SCNView dừng render -> 0% GPU!)
            if hud.isPausedByUser && hud.gameOverSummary == nil {
                PauseOverlayView(
                    modeTitle: mode.displayTitle,
                    thermalAdvice: thermal.thermalLevel.adviceText,
                    onResume: {
                        hud.isPausedByUser = false
                        controllerHolder.controller?.setExternallyPaused(false)
                    },
                    onRestart: {
                        hud.isPausedByUser = false
                        controllerHolder.controller?.requestRestart()
                    },
                    onExit: onExitToHome
                )
            }

            // Màn hình Tổng kết
            if let summary = hud.gameOverSummary {
                GameOverOverlayView(
                    summary: summary,
                    playableHero: settings.selectedPlayableHero,
                    onReplay: {
                        hud.gameOverSummary = nil
                        controllerHolder.controller?.requestRestart()
                    },
                    onExit: onExitToHome
                )
            }
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase != .active && hud.gameOverSummary == nil {
                hud.isPausedByUser = true
                controllerHolder.controller?.setExternallyPaused(true)
            }
        }
    }
}

final class Arena3DBox {
    var controller: DodgeArena3DController?
}

/// UIView kết hợp SCNView (Metal 3D) ở dưới và MOBAControlOverlayUIView (cảm ứng đa chạm) ở trên.
final class CombinedArena3DHostView: UIView {
    let scnView = SCNView()
    let touchOverlay = MOBAControlOverlayUIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black

        scnView.preferredFramesPerSecond = 60
        scnView.allowsCameraControl = false
        scnView.showsStatistics = false
        scnView.isJitteringEnabled = false
        scnView.isOpaque = true
        scnView.backgroundColor = .black
        addSubview(scnView)

        addSubview(touchOverlay)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scnView.frame = bounds
        touchOverlay.frame = bounds
        touchOverlay.controller?.updateViewportSize(width: bounds.width, height: bounds.height)
    }
}

struct OptimizedSCNViewRepresentable: UIViewRepresentable {
    let mode: GameMode
    let hudState: ArenaHUDState
    let box: Arena3DBox
    let targetFPS: Int
    let enableMSAA: Bool
    let isPaused: Bool
    let joystickStyle: JoystickStyle
    let oledPureDark: Bool
    let softShadowsEnabled: Bool
    let bootsSpeedEnabled: Bool
    let cameraPreset: ArenaCameraPreset
    let playableHeroID: String

    func makeUIView(context: Context) -> CombinedArena3DHostView {
        let screenBounds = UIScreen.main.bounds
        let host = CombinedArena3DHostView(frame: screenBounds)
        let controller = DodgeArena3DController(mode: mode, hudState: hudState)
        controller.updateViewportSize(width: screenBounds.width, height: screenBounds.height)
        box.controller = controller

        host.scnView.scene = controller.scene
        host.scnView.delegate = controller
        host.scnView.preferredFramesPerSecond = targetFPS
        host.scnView.antialiasingMode = enableMSAA ? .multisampling2X : .none
        host.scnView.rendersContinuously = !isPaused
        host.scnView.isPlaying = !isPaused

        host.touchOverlay.controller = controller
        host.touchOverlay.hudState = hudState
        host.touchOverlay.joystickStyle = joystickStyle
        host.touchOverlay.isOverlayPaused = isPaused
        return host
    }

    func updateUIView(_ host: CombinedArena3DHostView, context: Context) {
        if host.scnView.preferredFramesPerSecond != targetFPS {
            host.scnView.preferredFramesPerSecond = targetFPS
        }
        let desiredAA: SCNAntialiasingMode = enableMSAA ? .multisampling2X : .none
        if host.scnView.antialiasingMode != desiredAA {
            host.scnView.antialiasingMode = desiredAA
        }
        let shouldPlay = !isPaused
        if host.scnView.isPlaying != shouldPlay {
            host.scnView.isPlaying = shouldPlay
            host.scnView.rendersContinuously = shouldPlay
            host.scnView.scene?.isPaused = isPaused
        }
        if host.touchOverlay.joystickStyle != joystickStyle {
            host.touchOverlay.joystickStyle = joystickStyle
        }
        if host.touchOverlay.isOverlayPaused != isPaused {
            host.touchOverlay.isOverlayPaused = isPaused
        }
        box.controller?.requestVisualThemeRefresh()
    }
}

private struct PauseOverlayView: View {
    let modeTitle: String
    let thermalAdvice: String
    let onResume: () -> Void
    let onRestart: () -> Void
    let onExit: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.76).ignoresSafeArea()

            VStack(spacing: 14) {
                Text("TẠM DỪNG ĐẤU TRƯỜNG 3D")
                    .font(.system(size: 20, weight: .black, design: .rounded))
                    .foregroundColor(.white)

                Text(modeTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color(red: 0.35, green: 0.90, blue: 1.0))

                Text(thermalAdvice)
                    .font(.system(size: 11.5))
                    .foregroundColor(Color.white.opacity(0.70))
                    .multilineTextAlignment(.center)

                HStack(spacing: 12) {
                    Button(action: onResume) {
                        Text("Tiếp tục")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.black)
                            .frame(width: 115, height: 40)
                            .background(Color(red: 0.25, green: 0.90, blue: 1.0))
                            .clipShape(Capsule())
                    }

                    Button(action: onRestart) {
                        Text("Chơi lại")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 110, height: 40)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Capsule())
                    }

                    Button(action: onExit) {
                        Text("Trang chủ")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 110, height: 40)
                            .background(Color.red.opacity(0.35))
                            .clipShape(Capsule())
                    }
                }
            }
            .padding(24)
            .background(Color(red: 0.06, green: 0.09, blue: 0.14))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.15), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
    }
}

private struct GameOverOverlayView: View {
    let summary: RunSummary
    let playableHero: PlayableHeroDefinition
    let onReplay: () -> Void
    let onExit: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.80).ignoresSafeArea()

            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    HeroAvatarView(
                        image: HeroAvatarRenderer.shared.avatar(for: playableHero, size: 88),
                        size: 40
                    )
                    Text("KẾT THÚC LƯỢT TẬP")
                        .font(.system(size: 20, weight: .black, design: .rounded))
                        .foregroundColor(.white)
                    if summary.isNewRecord {
                        Text("KỶ LỤC MỚI!")
                            .font(.system(size: 11, weight: .black))
                            .foregroundColor(.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(red: 1.0, green: 0.84, blue: 0.24))
                            .clipShape(Capsule())
                    }
                }

                HStack(spacing: 14) {
                    SummaryStatTile(label: "Điểm số", value: "\(summary.score)", color: Color(red: 1.0, green: 0.84, blue: 0.25))
                    SummaryStatTile(label: "Sinh tồn", value: "\(summary.survivedSeconds)s", color: .white)
                    SummaryStatTile(label: "Đã né", value: "\(summary.skillsDodged)", color: Color(red: 0.24, green: 0.92, blue: 0.60))
                    SummaryStatTile(label: "Né sát nút", value: "\(summary.nearMissCount)", color: Color(red: 0.35, green: 0.88, blue: 1.0))
                }

                HStack(spacing: 12) {
                    Button(action: onReplay) {
                        Label("Tập lại ngay", systemImage: "arrow.clockwise")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.black)
                            .frame(width: 150, height: 42)
                            .background(Color(red: 0.25, green: 0.90, blue: 1.0))
                            .clipShape(Capsule())
                    }

                    Button(action: onExit) {
                        Text("Về trang chủ")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 130, height: 42)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Capsule())
                    }
                }
            }
            .padding(24)
            .background(Color(red: 0.06, green: 0.09, blue: 0.14))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.16), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
    }
}

private struct SummaryStatTile: View {
    let label: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 20, weight: .black, design: .monospaced))
                .foregroundColor(color)
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Color.white.opacity(0.68))
        }
        .frame(width: 92, height: 58)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
