import SwiftUI
import UIKit

/// Khóa giao diện toàn ứng dụng ở chế độ màn hình ngang (Landscape) giống đấu trường MOBA.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        .landscape
    }
}

@main
struct LQMDodgeLabApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var settings = PerformanceSettings.shared
    @StateObject private var thermal = ThermalManager.shared
    @StateObject private var scoreStore = ScoreStore.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(thermal)
                .environmentObject(scoreStore)
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
                .onChange(of: scenePhase) { newPhase in
                    if newPhase != .active {
                        // Dừng ngay bộ âm thanh khi rời ứng dụng để không giữ CPU/DSP thức
                        SoundEngine.shared.stop()
                    }
                }
        }
    }
}
