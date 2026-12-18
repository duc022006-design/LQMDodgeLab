import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: PerformanceSettings
    @EnvironmentObject private var thermal: ThermalManager
    @EnvironmentObject private var modelLoaderVM: ModelLoadingViewModel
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

                Text("GIỮ MÁT, ĐỒ HỌA 1:1M & MODEL 3D (.GLB)")
                    .font(.system(size: 16.5, weight: .black, design: .rounded))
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
                    // Cột trái: Chế độ giữ mát 3D, Camera 1:1m & Kho Model .GLB
                    VStack(alignment: .leading, spacing: 10) {
                        Text("CHẾ ĐỘ KHUNG HÌNH & GIỮ MÁT 3D")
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

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Góc quay Camera Phối Cảnh 1:1m (FOV 40°)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Color.white.opacity(0.85))
                            Picker("", selection: $settings.cameraPreset) {
                                ForEach(ArenaCameraPreset.allCases) { preset in
                                    Text(preset.title).tag(preset)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                        .padding(12)
                        .background(Color.white.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                        // Thẻ quản lý & nạp lại Model 3D (.glb) local
                        VStack(alignment: .leading, spacing: 9) {
                            HStack {
                                Label("TÀI NGUYÊN MODEL 3D (.GLB · 1.80M)", systemImage: "cube.transparent.fill")
                                    .font(.system(size: 11.5, weight: .heavy))
                                    .foregroundColor(Color(red: 0.24, green: 0.94, blue: 0.62))
                                Spacer()
                                Button {
                                    modelLoaderVM.reloadAssets()
                                } label: {
                                    Label("Nạp lại Model 3D (.glb)", systemImage: "arrow.clockwise.circle.fill")
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundColor(.black)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Color(red: 0.25, green: 0.90, blue: 1.0))
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }

                            VStack(spacing: 6) {
                                modelStatusRow(
                                    slot: .hero,
                                    label: "hero.glb (Tướng bạn)",
                                    source: modelLoaderVM.catalog?.heroSource ?? .proceduralFallback
                                )
                                modelStatusRow(
                                    slot: .enemy,
                                    label: "enemy.glb (Tướng địch)",
                                    source: modelLoaderVM.catalog?.enemySource ?? .proceduralFallback
                                )
                                modelStatusRow(
                                    slot: .map,
                                    label: "map.glb (Đường Giữa)",
                                    source: modelLoaderVM.catalog?.mapSource ?? .proceduralFallback
                                )
                            }

                            Text("Chép hero.glb, enemy.glb, map.glb vào ứng dụng Tệp (Files) -> Tập Né Chiêu LQM -> assets/models/ (hoặc Finder / iTunes File Sharing), sau đó bấm Nạp lại.")
                                .font(.system(size: 10.5))
                                .foregroundColor(Color.white.opacity(0.60))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .background(Color.white.opacity(0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(Color(red: 0.24, green: 0.94, blue: 0.62).opacity(0.28), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .frame(maxWidth: .infinity)

                    // Cột phải: Tùy chỉnh Gameplay 1:1m, Đồ họa Stylized & Điều khiển
                    VStack(alignment: .leading, spacing: 10) {
                        Text("TỐC CHẠY MOBA 1:1M, BÓNG ĐỔ & ĐIỀU KHIỂN")
                            .font(.system(size: 11.5, weight: .heavy))
                            .foregroundColor(Color(red: 1.0, green: 0.82, blue: 0.24))

                        VStack(spacing: 10) {
                            Toggle("Giày Tốc Chạy (440 MS · 6.2 m/s)", isOn: $settings.bootsSpeedEnabled)
                            Divider().background(Color.white.opacity(0.1))
                            Toggle("Bóng Đổ Mềm Stylized (Tự tắt khi máy ấm)", isOn: $settings.softShadowsEnabled)
                            Divider().background(Color.white.opacity(0.1))
                            Toggle("Tự bảo vệ khi máy ấm (Tự hạ FPS & tắt MSAA)", isOn: $settings.autoThermalProtection)
                            Divider().background(Color.white.opacity(0.1))
                            Toggle("Hiện mô hình Tướng Địch 3D (1.80m) tung chiêu", isOn: $settings.showEnemyCasterModels)
                            Divider().background(Color.white.opacity(0.1))
                            Toggle("Nền đá tối OLED (Giảm nhiệt màn hình)", isOn: $settings.oledPureDark)
                            Divider().background(Color.white.opacity(0.1))
                            Toggle("Hiện vòng Hitbox trụ 0.48m dưới chân tướng", isOn: $settings.showHitboxRing)
                            Divider().background(Color.white.opacity(0.1))
                            Toggle("Hiện nhãn nhiệt độ & FPS trên HUD", isOn: $settings.showThermalBadge)
                            Divider().background(Color.white.opacity(0.1))
                            Toggle("Âm thanh tổng hợp nhẹ", isOn: $settings.soundEnabled)
                            Divider().background(Color.white.opacity(0.1))
                            Toggle("Rung Taptic Engine (Tắt để mát hơn)", isOn: $settings.hapticsEnabled)
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(14)
                        .background(Color.white.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Kiểu Joystick trái (Phản hồi Zero-Inertia tức thì)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Color.white.opacity(0.8))
                            Picker("", selection: $settings.joystickStyle) {
                                ForEach(JoystickStyle.allCases) { style in
                                    Text(style.title).tag(style)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                        .padding(12)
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

    private func modelStatusRow(slot: ModelAssetSlot, label: String, source: ModelSourceKind) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.85))
                .lineLimit(1)
            Spacer(minLength: 4)
            ModelSourceBadgePill(source: source, slot: slot)
        }
    }
}
