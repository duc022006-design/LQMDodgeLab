import Foundation
import Combine

/// Chế độ tối ưu nhiệt độ & khung hình cho thiết bị iOS.
enum ThermalProfile: String, Codable, CaseIterable, Identifiable {
    /// Siêu Mát: khóa 45 FPS, tắt hạt trang trí & rung Taptic — lý tưởng luyện lâu không nóng máy
    case ecoCool
    /// Cân Bằng: 60 FPS ổn định, hiệu ứng sắc nét vừa phải, tự hạ FPS nếu máy ấm
    case balanced
    /// Phản Xạ Cao: ưu tiên 90/120 FPS (ProMotion) khi máy mát, tự giảm xuống 60/45 FPS ngay khi máy ấm
    case highRefresh

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ecoCool: return "Siêu Mát (45 FPS)"
        case .balanced: return "Cân Bằng (60 FPS)"
        case .highRefresh: return "ProMotion (Tự động 120→60)"
        }
    }

    var subtitle: String {
        switch self {
        case .ecoCool:
            return "Giảm tối đa tải GPU/CPU và nhiệt lượng. Tắt rung Taptic và hạt trang trí."
        case .balanced:
            return "Mượt 60 FPS ổn định, tự giảm hiệu ứng khi cảm biến báo máy ấm."
        case .highRefresh:
            return "Tận dụng màn hình 120Hz khi máy mát, tự động hạ về 60/45 FPS nếu máy nóng lên."
        }
    }

    var baseTargetFPS: Int {
        switch self {
        case .ecoCool: return 45
        case .balanced: return 60
        case .highRefresh: return 120
        }
    }
}

/// Kiểu điều khiển joystick trái.
enum JoystickStyle: String, Codable, CaseIterable, Identifiable {
    case floating
    case fixed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .floating: return "Linh hoạt (Chạm đâu hiện đó)"
        case .fixed: return "Cố định góc trái"
        }
    }
}

/// Lưu trữ cài đặt hiệu năng & điều khiển người dùng qua UserDefaults.
final class PerformanceSettings: ObservableObject {
    static let shared = PerformanceSettings()

    private let defaults = UserDefaults.standard

    @Published var thermalProfile: ThermalProfile {
        didSet { defaults.set(thermalProfile.rawValue, forKey: Keys.thermalProfile) }
    }

    @Published var autoThermalProtection: Bool {
        didSet { defaults.set(autoThermalProtection, forKey: Keys.autoThermalProtection) }
    }

    @Published var oledPureDark: Bool {
        didSet { defaults.set(oledPureDark, forKey: Keys.oledPureDark) }
    }

    @Published var soundEnabled: Bool {
        didSet { defaults.set(soundEnabled, forKey: Keys.soundEnabled) }
    }

    @Published var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Keys.hapticsEnabled) }
    }

    @Published var joystickStyle: JoystickStyle {
        didSet { defaults.set(joystickStyle.rawValue, forKey: Keys.joystickStyle) }
    }

    @Published var showThermalBadge: Bool {
        didSet { defaults.set(showThermalBadge, forKey: Keys.showThermalBadge) }
    }

    @Published var showHitboxRing: Bool {
        didSet { defaults.set(showHitboxRing, forKey: Keys.showHitboxRing) }
    }

    private enum Keys {
        static let thermalProfile = "lqm.thermalProfile"
        static let autoThermalProtection = "lqm.autoThermalProtection"
        static let oledPureDark = "lqm.oledPureDark"
        static let soundEnabled = "lqm.soundEnabled"
        static let hapticsEnabled = "lqm.hapticsEnabled"
        static let joystickStyle = "lqm.joystickStyle"
        static let showThermalBadge = "lqm.showThermalBadge"
        static let showHitboxRing = "lqm.showHitboxRing"
    }

    private init() {
        let savedProfile = defaults.string(forKey: Keys.thermalProfile).flatMap(ThermalProfile.init(rawValue:))
        self.thermalProfile = savedProfile ?? .balanced

        if defaults.object(forKey: Keys.autoThermalProtection) == nil {
            self.autoThermalProtection = true
        } else {
            self.autoThermalProtection = defaults.bool(forKey: Keys.autoThermalProtection)
        }

        if defaults.object(forKey: Keys.oledPureDark) == nil {
            self.oledPureDark = true
        } else {
            self.oledPureDark = defaults.bool(forKey: Keys.oledPureDark)
        }

        if defaults.object(forKey: Keys.soundEnabled) == nil {
            self.soundEnabled = true
        } else {
            self.soundEnabled = defaults.bool(forKey: Keys.soundEnabled)
        }

        if defaults.object(forKey: Keys.hapticsEnabled) == nil {
            self.hapticsEnabled = false // Mặc định tắt rung Taptic để tiết kiệm pin & nhiệt
        } else {
            self.hapticsEnabled = defaults.bool(forKey: Keys.hapticsEnabled)
        }

        let savedJoy = defaults.string(forKey: Keys.joystickStyle).flatMap(JoystickStyle.init(rawValue:))
        self.joystickStyle = savedJoy ?? .floating

        if defaults.object(forKey: Keys.showThermalBadge) == nil {
            self.showThermalBadge = true
        } else {
            self.showThermalBadge = defaults.bool(forKey: Keys.showThermalBadge)
        }

        if defaults.object(forKey: Keys.showHitboxRing) == nil {
            self.showHitboxRing = true
        } else {
            self.showHitboxRing = defaults.bool(forKey: Keys.showHitboxRing)
        }
    }
}
