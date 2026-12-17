import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: PerformanceSettings
    @EnvironmentObject private var thermal: ThermalManager
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button(action: onBack) {
                    Label("Quay lại", systemImage: "chevron.left")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.10))
                        .clipShape(Capsule())
                }

                Text("TỐI ƯU NHIỆT ĐỘ & CÀI ĐẶT")
                    .font(.system(size: 17, weight: .black, design: .rounded))
                    .foregroundColor(.white)

                Spacer()

                ThermalStatusPill(
                    level: thermal.thermalLevel,
                    fps: thermal.effectiveTargetFPS,
                    lowPower: thermal.isLowPowerMode
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)

            ScrollView {
                HStack(alignment: .top, spacing: 14) {
                    // Cột trái: Chế độ giữ mát & FPS
                    VStack(alignment: .leading, spacing: 10) {
                        Text("CHẾ ĐỘ KHUNG HÌNH & GIỮ MÁT")
                            .font(.system(size: 11.5, weight: .heavy))
                            .foregroundColor(Color(red: 0.35, green: 0.90, blue: 1.0))

                        ForEach(ThermalProfile.allCases) { profile in
                            let selected = settings.thermalProfile == profile
                            Button {
                                settings.thermalProfile = profile
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                                        .foregroundColor(selected ? Color(red: 0.25, green: 0.90, blue: 1.0) : Color.white.opacity(0.35))
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(profile.title)
                                            .font(.system(size: 13.5, weight: .bold))
                                            .foregroundColor(.white)
                                        Text(profile.subtitle)
                                            .font(.system(size: 11.5))
                                            .foregroundColor(Color.white.opacity(0.68))
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer()
                                }
                                .padding(11)
                                .background(selected ? Color(red: 0.14, green: 0.32, blue: 0.42).opacity(0.42) : Color.white.opacity(0.04))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(selected ? Color(red: 0.25, green: 0.90, blue: 1.0).opacity(0.75) : Color.white.opacity(0.10), lineWidth: 1)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }

                        // Hộp giải thích cơ chế tản nhiệt phần mềm
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Cơ chế chống nóng máy đã bật sẵn", systemImage: "cpu")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Color(red: 0.25, green: 0.92, blue: 0.60))
                            Text("• Dựng hình 100% bằng SpriteKit/Metal với texture vẽ sẵn (không dùng SKShapeNode hay hiệu ứng blur).\n• Tái sử dụng đối tượng (Object Pool) và tắt hoàn toàn Box2D physics.\n• Tự động dừng GPU về 0% ở màn menu/tạm dừng và hạ FPS theo cảm biến nhiệt iOS.")
                                .font(.system(size: 11))
                                .foregroundColor(Color.white.opacity(0.72))
                        }
                        .padding(12)
                        .background(Color.white.opacity(0.04))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .frame(maxWidth: .infinity)

                    // Cột phải: Tùy chỉnh chi tiết
                    VStack(alignment: .leading, spacing: 10) {
                        Text("TÙY CHỈNH HỆ THỐNG & ĐIỀU KHIỂN")
                            .font(.system(size: 11.5, weight: .heavy))
                            .foregroundColor(Color(red: 1.0, green: 0.82, blue: 0.24))

                        VStack(spacing: 10) {
                            Toggle("Tự bảo vệ khi máy ấm (Khuyên bật)", isOn: $settings.autoThermalProtection)
                            Divider().background(Color.white.opacity(0.1))
                            Toggle("Nền đen thuần OLED (Giảm nhiệt màn hình)", isOn: $settings.oledPureDark)
                            Divider().background(Color.white.opacity(0.1))
                            Toggle("Hiện vòng Hitbox nhân vật", isOn: $settings.showHitboxRing)
                            Divider().background(Color.white.opacity(0.1))
                            Toggle("Hiện nhãn nhiệt độ & FPS trên HUD", isOn: $settings.showThermalBadge)
                            Divider().background(Color.white.opacity(0.1))
                            Toggle("Âm thanh tổng hợp nhẹ", isOn: $settings.soundEnabled)
                            Divider().background(Color.white.opacity(0.1))
                            Toggle("Rung Taptic Engine (Tắt để mát hơn)", isOn: $settings.hapticsEnabled)
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(14)
                        .background(Color.white.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Kiểu Joystick trái")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Color.white.opacity(0.8))
                            Picker("", selection: $settings.joystickStyle) {
                                ForEach(JoystickStyle.allCases) { style in
                                    Text(style.title).tag(style)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                        .padding(14)
                        .background(Color.white.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
            }
        }
    }
}
