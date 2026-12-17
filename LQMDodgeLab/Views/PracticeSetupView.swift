import SwiftUI

struct PracticeSetupView: View {
    @Binding var config: PracticeConfig
    let onBack: () -> Void
    let onStart: () -> Void

    private let columns = [
        GridItem(.adaptive(minimum: 175), spacing: 10)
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

                Text("LUYỆN TƯỚNG RIÊNG (\(config.selectedHeroIDs.count)/16)")
                    .font(.system(size: 17, weight: .black, design: .rounded))
                    .foregroundColor(.white)

                Spacer()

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
                    Label("Vào tập", systemImage: "play.fill")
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
                    Text("Tốc độ:")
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

                Toggle("Hiện vòng Hitbox", isOn: $config.showHitboxGuides)
                    .toggleStyle(.switch)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .fixedSize()

                Spacer()
            }
            .padding(.horizontal, 18)

            // Danh sách 16 tướng
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(HeroSkillDefinition.allSixteen) { hero in
                        let isSelected = config.selectedHeroIDs.contains(hero.id)
                        let accent = Color(red: hero.color.r, green: hero.color.g, blue: hero.color.b)

                        Button {
                            toggleHero(hero.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Circle()
                                        .fill(accent)
                                        .frame(width: 9, height: 9)
                                    Text(hero.heroName)
                                        .font(.system(size: 14, weight: .heavy))
                                        .foregroundColor(.white)
                                    Spacer()
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(isSelected ? accent : Color.white.opacity(0.28))
                                }

                                Text(hero.skillName)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(accent)

                                Text(hero.tip)
                                    .font(.system(size: 10.5))
                                    .foregroundColor(Color.white.opacity(0.68))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(isSelected ? accent.opacity(0.14) : Color.white.opacity(0.04))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(isSelected ? accent.opacity(0.8) : Color.white.opacity(0.10), lineWidth: 1.2)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12))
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
