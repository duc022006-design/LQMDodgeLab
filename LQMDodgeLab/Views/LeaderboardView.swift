import SwiftUI

struct LeaderboardView: View {
    @EnvironmentObject private var scoreStore: ScoreStore
    let onBack: () -> Void
    let onPracticeHero: (String) -> Void

    @State private var selectedTab: Int = 0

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

                Text("BẢNG THÀNH TÍCH & TỶ LỆ NÉ 16 TƯỚNG")
                    .font(.system(size: 16.5, weight: .black, design: .rounded))
                    .foregroundColor(.white)

                Spacer()

                Picker("", selection: $selectedTab) {
                    Text("Top Điểm").tag(0)
                    Text("Theo 16 Tướng").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)

            if selectedTab == 0 {
                if scoreStore.topScores.isEmpty {
                    Spacer()
                    Text("Chưa có lượt tập nào. Hãy vào Sinh Tồn hoặc Thử Thách Ngày để lập kỷ lục!")
                        .font(.system(size: 14))
                        .foregroundColor(Color.white.opacity(0.65))
                    Spacer()
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(Array(scoreStore.topScores.enumerated()), id: \.element.id) { index, entry in
                                HStack {
                                    Text("#\(index + 1)")
                                        .font(.system(size: 14, weight: .black, design: .monospaced))
                                        .foregroundColor(index < 3 ? Color(red: 1.0, green: 0.84, blue: 0.24) : Color.white.opacity(0.65))
                                        .frame(width: 38, alignment: .leading)

                                    Text(entry.modeLabel)
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(.white)

                                    Spacer()

                                    Text("Né: \(entry.skillsDodged)")
                                        .font(.system(size: 12))
                                        .foregroundColor(Color(red: 0.25, green: 0.92, blue: 0.60))
                                        .frame(width: 85, alignment: .trailing)

                                    Text("\(entry.survivedSeconds)s")
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundColor(Color.white.opacity(0.75))
                                        .frame(width: 55, alignment: .trailing)

                                    Text("\(entry.score) đ")
                                        .font(.system(size: 14, weight: .black, design: .monospaced))
                                        .foregroundColor(Color(red: 1.0, green: 0.84, blue: 0.25))
                                        .frame(width: 90, alignment: .trailing)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(Color.white.opacity(0.05))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 14)
                    }
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 245), spacing: 10)], spacing: 10) {
                        ForEach(HeroSkillDefinition.allSixteen) { hero in
                            let stat = scoreStore.heroStats[hero.id] ?? HeroStatRecord()
                            let accent = Color(red: hero.color.r, green: hero.color.g, blue: hero.color.b)
                            let ratePct = Int((stat.dodgeRate * 100.0).rounded())

                            HStack(spacing: 10) {
                                HeroAvatarView(
                                    image: HeroAvatarRenderer.shared.avatar(for: hero, size: 88),
                                    size: 40
                                )

                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(hero.heroName) · \(hero.skillName)")
                                        .font(.system(size: 12.5, weight: .bold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Text(stat.total > 0 ? "Né \(stat.dodged)/\(stat.total) (\(ratePct)%)" : "Chưa chạm trán")
                                        .font(.system(size: 11))
                                        .foregroundColor(accent)
                                }

                                Spacer()

                                Button("Tập riêng") {
                                    onPracticeHero(hero.id)
                                }
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.black)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(accent)
                                .clipShape(Capsule())
                            }
                            .padding(10)
                            .background(Color.white.opacity(0.05))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 14)
                }
            }
        }
    }
}
