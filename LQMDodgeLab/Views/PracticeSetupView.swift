import SwiftUI

struct PracticeSetupView: View {
    @EnvironmentObject private var settings: PerformanceSettings
    @Binding var config: PracticeConfig
    let onBack: () -> Void
    let onStart: () -> Void

    private let columns = [
        GridItem(.adaptive(minimum: 195), spacing: 10)
    ]

    private let speedOptions: [Float] = [0.75, 1.0, 1.25, 1.5]

    var body: some View {
        VStack(spacing: 10) {
            // Top bar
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

                Text("PHÒNG TẬP 3D — CHỌN TƯỚNG ĐỊCH (\(config.selectedHeroIDs.count)/16)")
                    .font(.system(size: 16.5, weight: .black, design: .rounded))
                    .foregroundColor(.white)

                Spacer()

                Button("3 Chiêu Benchmark") {
                    config.selectedHeroIDs = ["grakk_hook", "dieuthuyen_freeze", "elsu_snipe"]
                    config.speedMultiplier = 1.0
                }
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(Color(red: 1.0, green: 0.84, blue: 0.28))

                Button("Chọn tất cả") {
                    config.selectedHeroIDs = HeroSkillDefinition.allSixteen.map(\.id)
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(red: 0.35, green: 0.90, blue: 1.0))

                Button("Bỏ chọn") {
                    config.selectedHeroIDs = []
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color.white.opacity(0.65))

                Button(action: onStart) {
                    Label("Vào sân 3D", systemImage: "play.fill")
                        .font(.system(size: 13.5, weight: .black))
                        .foregroundColor(.black)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(config.selectedHeroIDs.isEmpty ? Color.gray : Color(red: 0.25, green: 0.90, blue: 1.0))
                        .clipShape(Capsule())
                }
                .disabled(config.selectedHeroIDs.isEmpty)
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)

            // Tùy chỉnh nhanh tốc độ & máu
            HStack(spacing: 16) {
                HStack(spacing: 6) {
                    Text("Tốc độ chiêu:")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color.white.opacity(0.75))
                    ForEach(speedOptions, id: \.self) { spd in
                        let selected = abs(config.speedMultiplier - spd) < 0.01
                        Button {
                            config.speedMultiplier = spd
                        } label: {
                            Text(String(format: "%.2gx", spd))
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .foregroundColor(selected ? .black : .white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(selected ? Color(red: 1.0, green: 0.82, blue: 0.24) : Color.white.opacity(0.10))
                                .clipShape(Capsule())
                        }
                    }
                }

                Toggle("Máu vô hạn", isOn: $config.infiniteHealth)
                    .toggleStyle(.switch)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .fixedSize()

                Toggle("Hiện vòng Hitbox 3D", isOn: $config.showHitboxGuides)
                    .toggleStyle(.switch)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .fixedSize()

                Toggle("Giày 6.2m/s", isOn: $settings.bootsSpeedEnabled)
                    .toggleStyle(.switch)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color(red: 0.24, green: 0.94, blue: 0.62))
                    .fixedSize()

                Spacer()
            }
            .padding(.horizontal, 18)

            // Danh sách 16 tướng với Avatar chân dung riêng từng vị tướng!
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(HeroSkillDefinition.allSixteen) { hero in
                        let isSelected = config.selectedHeroIDs.contains(hero.id)
                        let accent = Color(red: hero.color.r, green: hero.color.g, blue: hero.color.b)

                        Button {
                            toggleHero(hero.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 10) {
                                    HeroAvatarView(
                                        image: HeroAvatarRenderer.shared.avatar(for: hero, size: 96),
                                        size: 44
                                    )

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(hero.heroName)
                                            .font(.system(size: 14.5, weight: .heavy))
                                            .foregroundColor(.white)
                                        Text(hero.skillName)
                                            .font(.system(size: 11.5, weight: .bold))
                                            .foregroundColor(accent)
                                            .lineLimit(1)
                                    }

                                    Spacer(minLength: 2)

                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 18))
                                        .foregroundColor(isSelected ? accent : Color.white.opacity(0.28))
                                }

                                Text(hero.tip)
                                    .font(.system(size: 10.5))
                                    .foregroundColor(Color.white.opacity(0.70))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(isSelected ? accent.opacity(0.15) : Color.white.opacity(0.04))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(isSelected ? accent.opacity(0.85) : Color.white.opacity(0.10), lineWidth: 1.3)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
            }
        }
    }

    private func toggleHero(_ id: String) {
        if let idx = config.selectedHeroIDs.firstIndex(of: id) {
            config.selectedHeroIDs.remove(at: idx)
        } else {
            config.selectedHeroIDs.append(id)
        }
    }
}
