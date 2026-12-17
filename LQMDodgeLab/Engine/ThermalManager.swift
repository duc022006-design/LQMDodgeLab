import Foundation
import Combine
import UIKit

/// Mức độ nhiệt độ đơn giản hóa để hiển thị và điều tiết GPU/CPU.
enum ThermalLevel: Int, Equatable {
    case cool = 0       // ProcessInfo.ThermalState.nominal
    case warm = 1       // .fair
    case hot = 2        // .serious
    case critical = 3   // .critical

    init(systemState: ProcessInfo.ThermalState) {
        switch systemState {
        case .nominal:  self = .cool
        case .fair:     self = .warm
        case .serious:  self = .hot
        case .critical: self = .critical
        @unknown default: self = .warm
        }
    }

    var shortLabel: String {
        switch self {
        case .cool:     return "Mát"
        case .warm:     return "Hơi ấm"
        case .hot:      return "Ấm"
        case .critical: return "Nóng"
        }
    }

    var adviceText: String {
        switch self {
        case .cool:
            return "Nhiệt độ máy ổn định."
        case .warm:
            return "Máy hơi ấm — đã tự giảm hiệu ứng phụ để giữ mát."
        case .hot:
            return "Máy đang ấm — đã tự hạ FPS và tắt rung để hạ nhiệt."
        case .critical:
            return "Máy quá nóng — đang giới hạn 30 FPS. Nên nghỉ vài phút hoặc hạ độ sáng."
        }
    }
}

/// Bộ điều tiết nhiệt độ thời gian thực: lắng nghe cảm biến nhiệt iOS & Chế độ Nguồn điện thấp
/// để tự động hạ FPS, giảm hiệu ứng phụ và tắt Taptic Engine trước khi iPhone bị nóng máy.
final class ThermalManager: ObservableObject {
    static let shared = ThermalManager()

    @Published private(set) var thermalLevel: ThermalLevel
    @Published private(set) var isLowPowerMode: Bool
    @Published private(set) var effectiveTargetFPS: Int = 60
    @Published private(set) var allowSecondaryEffects: Bool = true
    @Published private(set) var allowHapticsNow: Bool = false

    private let settings: PerformanceSettings
    private var cancellables = Set<AnyCancellable>()
    private var observers: [NSObjectProtocol] = []

    private init(settings: PerformanceSettings = .shared) {
        self.settings = settings
        self.thermalLevel = ThermalLevel(systemState: ProcessInfo.processInfo.thermalState)
        self.isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        recomputeBudget()
        subscribeNotifications()
    }

    deinit {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    /// Hàm thuần tính toán FPS tối ưu — dễ kiểm thử đơn vị (XCTest).
    static func computeEffectiveFPS(
        profile: ThermalProfile,
        thermalLevel: ThermalLevel,
        isLowPowerMode: Bool,
        autoProtection: Bool,
        maxHardwareFPS: Int
    ) -> Int {
        var fps = min(profile.baseTargetFPS, max(30, maxHardwareFPS))

        // Khi bật Chế độ Nguồn điện thấp của iOS, khóa tối đa 45 FPS để tránh nóng & tụt pin
        if isLowPowerMode && autoProtection {
            fps = min(fps, 45)
        }

        guard autoProtection else {
            return max(30, fps)
        }

        switch thermalLevel {
        case .cool:
            break
        case .warm:
            // Hạ ProMotion 120Hz về 60Hz ngay khi máy bắt đầu hơi ấm
            fps = min(fps, 60)
        case .hot:
            fps = min(fps, 45)
        case .critical:
            fps = 30
        }

        return max(30, fps)
    }

    func recomputeBudget() {
        let maxHW = UIScreen.main.maximumFramesPerSecond
        let fps = Self.computeEffectiveFPS(
            profile: settings.thermalProfile,
            thermalLevel: thermalLevel,
            isLowPowerMode: isLowPowerMode,
            autoProtection: settings.autoThermalProtection,
            maxHardwareFPS: maxHW
        )

        let secondaryAllowed: Bool
        if settings.thermalProfile == .ecoCool || isLowPowerMode {
            secondaryAllowed = false
        } else if settings.autoThermalProtection && thermalLevel.rawValue >= ThermalLevel.warm.rawValue {
            secondaryAllowed = false
        } else {
            secondaryAllowed = true
        }

        let hapticsAllowed: Bool
        if !settings.hapticsEnabled || settings.thermalProfile == .ecoCool || isLowPowerMode {
            hapticsAllowed = false
        } else if settings.autoThermalProtection && thermalLevel.rawValue >= ThermalLevel.hot.rawValue {
            hapticsAllowed = false
        } else {
            hapticsAllowed = true
        }

        if effectiveTargetFPS != fps { effectiveTargetFPS = fps }
        if allowSecondaryEffects != secondaryAllowed { allowSecondaryEffects = secondaryAllowed }
        if allowHapticsNow != hapticsAllowed { allowHapticsNow = hapticsAllowed }
    }

    private func subscribeNotifications() {
        let center = NotificationCenter.default

        let thermalToken = center.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.thermalLevel = ThermalLevel(systemState: ProcessInfo.processInfo.thermalState)
            self.recomputeBudget()
        }

        let powerToken = center.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
            self.recomputeBudget()
        }

        observers = [thermalToken, powerToken]

        settings.$thermalProfile
            .combineLatest(settings.$autoThermalProtection, settings.$hapticsEnabled)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _ in
                self?.recomputeBudget()
            }
            .store(in: &cancellables)
    }
}
