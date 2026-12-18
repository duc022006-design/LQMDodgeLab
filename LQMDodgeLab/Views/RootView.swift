import SwiftUI

enum AppScreen: Equatable {
    case home
    case arena(GameMode)
    case practiceSetup
    case leaderboard
    case settings
}

struct RootView: View {
    @EnvironmentObject private var settings: PerformanceSettings
    @StateObject private var modelLoaderVM = ModelLoadingViewModel()
    @State private var screen: AppScreen = .home
    @State private var practiceConfig: PracticeConfig = .default

    var body: some View {
        ZStack {
            // Nền tối thuần OLED giúp giảm tiêu thụ điện năng màn hình ở mọi menu
            (settings.oledPureDark
                ? Color(red: 0.02, green: 0.03, blue: 0.05)
                : Color(red: 0.05, green: 0.07, blue: 0.12))
                .ignoresSafeArea()

            switch screen {
            case .home:
                HomeMenuView(
                    onStartEndless: { screen = .arena(.endless) },
                    onStartDaily: {
                        let key = SplitMix64Generator.todayDateKey()
                        screen = .arena(.dailyChallenge(dateKey: key))
                    },
                    onOpenPractice: { screen = .practiceSetup },
                    onOpenLeaderboard: { screen = .leaderboard },
                    onOpenSettings: { screen = .settings }
                )

            case .arena(let mode):
                ArenaContainerView(
                    mode: mode,
                    onExitToHome: {
                        SoundEngine.shared.stop()
                        screen = .home
                    }
                )
                .id(mode)

            case .practiceSetup:
                PracticeSetupView(
                    config: $practiceConfig,
                    onBack: { screen = .home },
                    onStart: {
                        screen = .arena(.customPractice(practiceConfig))
                    }
                )

            case .leaderboard:
                LeaderboardView(
                    onBack: { screen = .home },
                    onPracticeHero: { heroID in
                        practiceConfig.selectedHeroIDs = [heroID]
                        screen = .arena(.customPractice(practiceConfig))
                    }
                )

            case .settings:
                SettingsView(onBack: { screen = .home })
            }

            // Lớp phủ nạp tài nguyên 3D bất đồng bộ (.glb local hoặc model 3D 1.80m tích hợp) khi khởi động / nạp lại
            ModelLoadingOverlayView(viewModel: modelLoaderVM)
                .zIndex(50)
        }
        .environmentObject(modelLoaderVM)
    }
}
