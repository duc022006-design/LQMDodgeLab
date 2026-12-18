import SwiftUI

struct HomeMenuView: View {
    @EnvironmentObject private var settings: PerformanceSettings
    @EnvironmentObject private var thermal: ThermalManager
    @EnvironmentObject private var scoreStore: ScoreStore
    @EnvironmentObject private var modelLoaderVM: ModelLoadingViewModel

    let onStartEndless: () -> Void
    let onStartDaily: () -> Void
    let onOpenPractice: () -> Void
    let onOpenLeaderboard: () -> Void
    let onOpenSettings: () -> Void

    private let previewEnemies = Array(HeroSkillDefinition.allSixteen.prefix(6))

    var body: some View {
        VStack(spacing: 11) {
            // Thanh tiêu đề trên cùng
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("TẬP NÉ CHIÊU LQM")
                            .font(.system(size: 21, weight: .black, design: .rounded))
                            .foregroundColor(.white)
                        Text("3D 1:1M")
                            .font(.system(size: 10, weight: .black))
                            .foregroundColor(.black)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color(red: 1.0, green: 0.82, blue: 0.24))
                            .clipShape(Capsule())
                        ModelSourceBadgePill(
                            source: modelLoaderVM.catalog?.heroSource ?? .proceduralFallback,
                            slot: .hero
                        )
                    }
                    Text("Đường Giữa 25m tỷ lệ thực 1:1m · Sông & 4 Bụi Cỏ · Tướng 1.80m (.glb / 3D tích hợp)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(Color.white.opacity(0.65))
                }

                Spacer()

                ThermalStatusPill(
                    level: thermal.thermalLevel,
                    fps: thermal.effectiveTargetFPS,
                    lowPower: thermal.isLowPowerMode
                )

                Button(action: onOpenLeaderboard) {
                    Label("Thành tích", systemImage: "trophy.fill")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.10))
                        .clipShape(Capsule())
                }

                Button(action: onOpenSettings) {
                    Label("Giữ mát & 3D", systemImage: "thermometer.snowflake")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(Color(red: 0.35, green: 0.90, blue: 1.0))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(Color(red: 0.14, green: 0.32, blue: 0.42).opacity(0.48))
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)

            // Thanh chọn Tướng 3D người chơi điều khiển (Nakroth / Violet / Hayate / Lauriel) kèm Avatar chân dung!
            HStack(spacing: 10) {
                Text("TƯỚNG CỦA BẠN:")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(Color(red: 1.0, green: 0.82, blue: 0.24))

                ForEach(PlayableHeroDefinition.allPlayable) { hero in
                    let selected = settings.selectedPlayableHeroID == hero.id
                    let accent = Color(red: hero.primaryColor.r, green: hero.primaryColor.g, blue: hero.primaryColor.b)
                    Button {
                        settings.selectedPlayableHeroID = hero.id
                    } label: {
                        HStack(spacing: 7) {
                            HeroAvatarView(
                                image: HeroAvatarRenderer.shared.avatar(for: hero, size: 72),
                                size: 30
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text(hero.name)
                                    .font(.system(size: 12, weight: .heavy))
                                    .foregroundColor(.white)
                                Text(hero.dashSkillName)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundColor(accent)
                            }
                        }
                        .padding(.leading, 5)
                        .padding(.trailing, 11)
                        .padding(.vertical, 4)
                        .background(selected ? accent.opacity(0.22) : Color.white.opacity(0.05))
                        .overlay(
                            Capsule().stroke(selected ? accent : Color.white.opacity(0.12), lineWidth: selected ? 1.6 : 1.0)
                        )
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                // Nút bật/tắt nhanh Giày Tốc Chạy (380 MS -> 440 MS · 6.20 m/s)
                Button {
                    settings.bootsSpeedEnabled.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: settings.bootsSpeedEnabled ? "hare.fill" : "figure.run")
                            .font(.system(size: 11, weight: .bold))
                        Text(settings.bootsSpeedEnabled ? "Giày 440 MS (6.2m/s)" : "Tốc gốc (5.35m/s)")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(settings.bootsSpeedEnabled ? .black : Color.white.opacity(0.88))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        settings.bootsSpeedEnabled
                            ? Color(red: 0.24, green: 0.94, blue: 0.62)
                            : Color.white.opacity(0.08)
                    )
                    .overlay(
                        Capsule().stroke(
                            settings.bootsSpeedEnabled
                                ? Color(red: 0.24, green: 0.94, blue: 0.62)
                                : Color.white.opacity(0.16),
                            lineWidth: 1
                        )
                    )
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)

            // 3 Thẻ chế độ chơi màn ngang
            HStack(spacing: 13) {
                ModeCardButton(
                    badge: "ĐẤU TRƯỜNG 3D",
                    title: "Sinh Tồn",
                    subtitle: "Bóng 16 tướng địch hiện ra ở rìa sân 3D tung chiêu tăng tốc theo từng sóng.",
                    statText: "Kỷ lục: \(scoreStore.endlessBestScore) đ · \(scoreStore.endlessBestSeconds)s",
                    accentColor: Color(red: 0.15, green: 0.82, blue: 0.98),
                    icon: "flame.fill",
                    previewAvatars: Array(HeroSkillDefinition.allSixteen.prefix(4)),
                    action: onStartEndless
                )

                ModeCardButton(
                    badge: "HÔM NAY · \(SplitMix64Generator.todayDateKey())",
                    title: "Thử Thách Ngày",
                    subtitle: "Chuỗi chiêu 3D cố định theo ngày để luyện phản xạ và phá kỷ lục mỗi ngày.",
                    statText: "Hôm nay: \(scoreStore.todayDailyBest()) điểm",
                    accentColor: Color(red: 1.0, green: 0.78, blue: 0.22),
                    icon: "calendar.badge.clock",
                    previewAvatars: Array(HeroSkillDefinition.allSixteen.dropFirst(4).prefix(4)),
                    action: onStartDaily
                )

                ModeCardButton(
                    badge: "CHỌN RIÊNG 16 TƯỚNG",
                    title: "Phòng Tập 3D",
                    subtitle: "Chọn riêng Elsu, Grakk, Yue, Điêu Thuyền... Chỉnh tốc độ đạn & máu vô hạn.",
                    statText: "Đã né tổng: \(scoreStore.totalSkillsDodged) chiêu",
                    accentColor: Color(red: 0.70, green: 0.48, blue: 1.0),
                    icon: "scope",
                    previewAvatars: previewEnemies,
                    action: onOpenPractice
                )
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
        }
    }
}

private struct ModeCardButton: View {
    let badge: String
    let title: String
    let subtitle: String
    let statText: String
    let accentColor: Color
    let icon: String
    let previewAvatars: [HeroSkillDefinition]
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(badge)
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundColor(accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(accentColor.opacity(0.16))
                        .clipShape(Capsule())
                    Spacer()
                    Image(systemName: icon)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(accentColor)
                }

                Text(title)
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)

                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(Color.white.opacity(0.72))
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)

                // Hàng Avatar chân dung tướng địch trực quan
                HStack(spacing: -6) {
                    ForEach(previewAvatars) { enemy in
                        HeroAvatarView(
                            image: HeroAvatarRenderer.shared.avatar(for: enemy, size: 64),
                            size: 28
                        )
                        .overlay(Circle().stroke(Color.black, lineWidth: 1.5))
                    }
                }
                .padding(.top, 2)

                Spacer(minLength: 2)

                HStack {
                    Text(statText)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(Color.white.opacity(0.88))
                    Spacer()
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 22))
                        .foregroundColor(accentColor)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.white.opacity(0.05))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(accentColor.opacity(0.38), lineWidth: 1.2)
            )
            .clipShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }
}

struct ThermalStatusPill: View {
    let level: ThermalLevel
    let fps: Int
    let lowPower: Bool

    private var dotColor: Color {
        switch level {
        case .cool: return Color(red: 0.22, green: 0.92, blue: 0.56)
        case .warm: return Color(red: 1.0, green: 0.80, blue: 0.22)
        case .hot: return Color(red: 1.0, green: 0.50, blue: 0.18)
        case .critical: return Color(red: 1.0, green: 0.25, blue: 0.30)
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)
            Text("\(level.shortLabel) · \(fps) FPS\(lowPower ? " · Tiết kiệm" : "")")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.black.opacity(0.60))
        .overlay(
            Capsule().stroke(dotColor.opacity(0.45), lineWidth: 1)
        )
        .clipShape(Capsule())
    }
}
