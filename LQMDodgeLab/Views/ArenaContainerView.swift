import SwiftUI
import SpriteKit

/// Container đấu trường: gắn SKView tối ưu Metal bên dưới, HUD cực nhẹ (không dùng blur GPU) ở trên.
struct ArenaContainerView: View {
    let mode: GameMode
    let onExitToHome: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var settings: PerformanceSettings
    @EnvironmentObject private var thermal: ThermalManager

    @StateObject private var hud = ArenaHUDState()
    @State private var sceneHolder = SceneBox()

    private var shouldPauseGPU: Bool {
        hud.isPausedByUser || hud.gameOverSummary != nil || scenePhase != .active
    }

    var body: some View {
        ZStack {
            OptimizedSKViewRepresentable(
                mode: mode,
                hudState: hud,
                sceneBox: sceneHolder,
                targetFPS: thermal.effectiveTargetFPS,
                isPaused: shouldPauseGPU,
                oledPureDark: settings.oledPureDark
            )
            .ignoresSafeArea()

            // Thanh HUD phía trên (chỉ re-render khi số nguyên đổi, không có Material blur)
            VStack {
                HStack(spacing: 10) {
                    // Máu
                    HStack(spacing: 4) {
                        if hud.infiniteHP {
                            Image(systemName: "infinity")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(Color(red: 0.35, green: 0.92, blue: 1.0))
                            Text("Luyện tập")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(.white)
                        } else {
                            ForEach(0..<hud.maxHP, id: \.self) { idx in
                                Image(systemName: idx < hud.hp ? "heart.fill" : "heart")
                                    .font(.system(size: 14))
                                    .foregroundColor(idx < hud.hp ? Color(red: 1.0, green: 0.30, blue: 0.36) : Color.white.opacity(0.28))
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.62))
                    .clipShape(Capsule())

                    // Điểm & Thời gian & Wave
                    HStack(spacing: 12) {
                        Label("\(hud.score)", systemImage: "star.fill")
                            .foregroundColor(Color(red: 1.0, green: 0.84, blue: 0.25))
                        Label("\(hud.elapsedSeconds)s", systemImage: "timer")
                            .foregroundColor(.white)
                        Text("Sóng \(hud.waveLevel)")
                            .foregroundColor(Color(red: 0.35, green: 0.90, blue: 1.0))
                    }
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.62))
                    .clipShape(Capsule())

                    if !hud.calloutText.isEmpty {
                        Text(hud.calloutText)
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundColor(Color(red: 1.0, green: 0.90, blue: 0.35))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.68))
                            .clipShape(Capsule())
                    }

                    Spacer()

                    if settings.showThermalBadge {
                        ThermalStatusPill(
                            level: thermal.thermalLevel,
                            fps: thermal.effectiveTargetFPS,
                            lowPower: thermal.isLowPowerMode
                        )
                    }

                    Button {
                        hud.isPausedByUser = true
                        sceneHolder.scene?.setExternallyPaused(true)
                    } label: {
                        Image(systemName: "pause.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 34, height: 34)
                            .background(Color.black.opacity(0.65))
                            .clipShape(Circle())
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)

                Spacer()
            }

            // Lớp phủ Tạm dừng (khi bật, SKView.isPaused = true -> 0% GPU!)
            if hud.isPausedByUser && hud.gameOverSummary == nil {
                PauseOverlayView(
                    modeTitle: mode.displayTitle,
                    thermalAdvice: thermal.thermalLevel.adviceText,
                    onResume: {
                        hud.isPausedByUser = false
                        sceneHolder.scene?.setExternallyPaused(false)
                    },
                    onRestart: {
                        hud.isPausedByUser = false
                        sceneHolder.scene?.restartGame()
                    },
                    onExit: onExitToHome
                )
            }

            // Bảng tổng kết kết thúc trận
            if let summary = hud.gameOverSummary {
                GameOverOverlayView(
                    summary: summary,
                    onReplay: {
                        hud.gameOverSummary = nil
                        sceneHolder.scene?.restartGame()
                    },
                    onExit: onExitToHome
                )
            }
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase != .active && hud.gameOverSummary == nil {
                hud.isPausedByUser = true
                sceneHolder.scene?.setExternallyPaused(true)
            }
        }
    }
}

/// Tham chiếu nhẹ tới scene hiện tại không kích hoạt re-render SwiftUI.
final class SceneBox {
    weak var scene: DodgeArenaScene?
}

/// Wrapper trực tiếp SKView của UIKit để kiểm soát tối đa Metal batching, FPS động và dừng GPU khi rảnh.
struct OptimizedSKViewRepresentable: UIViewRepresentable {
    let mode: GameMode
    let hudState: ArenaHUDState
    let sceneBox: SceneBox
    let targetFPS: Int
    let isPaused: Bool
    let oledPureDark: Bool

    func makeUIView(context: Context) -> SKView {
        let view = SKView(frame: UIScreen.main.bounds)
        // Các cờ tối ưu băng thông & batching Metal cực kỳ quan trọng trên iOS:
        view.allowsTransparency = false
        view.ignoresSiblingOrder = true
        view.shouldCullNonVisibleNodes = true
        view.showsFPS = false
        view.showsNodeCount = false
        view.showsDrawCount = false
        view.isMultipleTouchEnabled = true
        view.preferredFramesPerSecond = targetFPS

        let screenBounds = UIScreen.main.bounds
        let landscapeW = max(screenBounds.width, screenBounds.height)
        let landscapeH = min(screenBounds.width, screenBounds.height)
        let initialSize = CGSize(width: max(480, landscapeW), height: max(300, landscapeH))
        let scene = DodgeArenaScene(size: initialSize, mode: mode, hudState: hudState)
        sceneBox.scene = scene
        view.presentScene(scene)
        return view
    }

    func updateUIView(_ uiView: SKView, context: Context) {
        if uiView.preferredFramesPerSecond != targetFPS {
            uiView.preferredFramesPerSecond = targetFPS
        }
        if uiView.isPaused != isPaused {
            uiView.isPaused = isPaused
        }
        sceneBox.scene?.refreshVisualPreferences()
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
                Text("TẠM DỪNG")
                    .font(.system(size: 22, weight: .black, design: .rounded))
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
    let onReplay: () -> Void
    let onExit: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.80).ignoresSafeArea()

            VStack(spacing: 14) {
                HStack(spacing: 8) {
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

                HStack(spacing: 16) {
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
        .frame(width: 92, height: 60)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
