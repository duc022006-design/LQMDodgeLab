import SwiftUI

struct HomeMenuView: View {
    @EnvironmentObject private var settings: PerformanceSettings
    @EnvironmentObject private var thermal: ThermalManager
    @EnvironmentObject private var scoreStore: ScoreStore

    let onStartEndless: () -> Void
    let onStartDaily: () -> Void
    let onOpenPractice: () -> Void
    let onOpenLeaderboard: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            // Thanh tiêu đề trên cùng
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TẬP NÉ CHIÊU LQM")
                        .font(.system(size: 22, weight: .black, design: .rounded))
                        .foregroundColor(.white)
                    Text("16 chiêu thức định hướng · Tối ưu Metal giữ mát iPhone")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Color.white.opacity(0.65))
                }

                Spacer()

                // Trạng thái nhiệt độ & FPS trực tiếp
                ThermalStatusPill(
                    level: thermal.thermalLevel,
                    fps: thermal.effectiveTargetFPS,
                    lowPower: thermal.isLowPowerMode
                )

                Button(action: onOpenLeaderboard) {
                    Label("Thành tích", systemImage: "trophy.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.10))
                        .clipShape(Capsule())
                }

                Button(action: onOpenSettings) {
                    Label("Giữ mát", systemImage: "thermometer.snowflake")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color(red: 0.35, green: 0.90, blue: 1.0))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(red: 0.14, green: 0.32, blue: 0.42).opacity(0.45))
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)

            // 3 Thẻ chế độ chơi màn ngang
            HStack(spacing: 14) {
                ModeCardButton(
                    badge: "CHUẨN ĐẤU TRƯỜNG",
                    title: "Sinh Tồn",
                    subtitle: "Độ khó tăng dần theo sóng. Né cả 16 chiêu thức và lập kỷ lục cá nhân.",
                    statText: "Kỷ lục: \(scoreStore.endlessBestScore) điểm · \(scoreStore.endlessBestSeconds)s",
                    accentColor: Color(red: 0.15, green: 0.80, blue: 0.98),
                    icon: "flame.fill",
                    action: onStartEndless
                )

                ModeCardButton(
                    badge: "HÔM NAY · \(SplitMix64Generator.todayDateKey())",
                    title: "Thử Thách Ngày",
                    subtitle: "Chuỗi chiêu cố định theo ngày để luyện vượt mốc phản xạ mỗi ngày.",
                    statText: "Tốt nhất hôm nay: \(scoreStore.todayDailyBest()) điểm",
                    accentColor: Color(red: 1.0, green: 0.78, blue: 0.22),
                    icon: "calendar.badge.clock",
                    action: onStartDaily
                )

                ModeCardButton(
                    badge: "16 VỊ TƯỚNG",
                    title: "Luyện Tướng Riêng",
                    subtitle: "Chọn riêng Elsu, Grakk, Yue, Iggy... Chỉnh tốc độ đạn và bật máu vô hạn.",
                    statText: "Đã né tổng: \(scoreStore.totalSkillsDodged) chiêu",
                    accentColor: Color(red: 0.68, green: 0.48, blue: 1.0),
                    icon: "scope",
                    action: onOpenPractice
                )
            }
            .padding(.horizontal, 20)

            // Thanh hướng dẫn nhanh
            HStack(spacing: 18) {
                ControlHintPill(key: "Trái", detail: "Joystick di chuyển")
                ControlHintPill(key: "LƯỚT", detail: "Chạm hoặc kéo định hướng (4.2s)")
                ControlHintPill(key: "T.BIẾN", detail: "Dịch chuyển qua chiêu (11s)")
                ControlHintPill(key: "MIỄN", detail: "Miễn sát thương 0.6s (9.5s)")
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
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
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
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
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(accentColor)
                }

                Text(title)
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)

                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundColor(Color.white.opacity(0.72))
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)

                Spacer(minLength: 4)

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
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.white.opacity(0.05))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(accentColor.opacity(0.35), lineWidth: 1.2)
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
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.55))
        .overlay(
            Capsule().stroke(dotColor.opacity(0.45), lineWidth: 1)
        )
        .clipShape(Capsule())
    }
}

private struct ControlHintPill: View {
    let key: String
    let detail: String

    var body: some View {
        HStack(spacing: 6) {
            Text(key)
                .font(.system(size: 10.5, weight: .black))
                .foregroundColor(Color(red: 0.35, green: 0.90, blue: 1.0))
            Text(detail)
                .font(.system(size: 11))
                .foregroundColor(Color.white.opacity(0.68))
        }
        .lineLimit(1)
    }
}
