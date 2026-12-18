import Foundation
import Combine

/// Chế độ tối ưu nhiệt độ & khung hình cho thiết bị iOS khi chạy đấu trường 3D.
enum ThermalProfile: String, Codable, CaseIterable, Identifiable {
    /// Siêu Mát: khóa 45 FPS, tắt MSAA 3D, tắt hạt phụ & rung Taptic — cực mát khi luyện lâu
    case ecoCool
    /// Cân Bằng: 60 FPS ổn định, khử răng cưa nhẹ, tự hạ hiệu ứng nếu máy ấm
    case balanced
    /// ProMotion: mở 120 FPS khi máy mát, tự động hạ về 60/45 FPS ngay khi máy hơi ấm
    case highRefresh

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ecoCool: return "Siêu Mát (45 FPS · Tắt MSAA)"
        case .balanced: return "Cân Bằng (60 FPS · Chuẩn 3D)"
        case .highRefresh: return "ProMotion (Tự động 120→60)"
        }
    }

    var subtitle: String {
        switch self {
        case .ecoCool:
            return "Tắt khử răng cưa đa mẫu, tắt hiệu ứng phụ & Taptic. Chơi 3D lâu vẫn mát máy."
        case .balanced:
            return "Mượt 60 FPS với MSAA 2x sắc nét, tự giảm tải GPU khi cảm biến báo ấm."
        case .highRefresh:
            return "Tận dụng màn 120Hz trên iPhone Pro khi máy mát, tự hạ về 60/45 FPS nếu ấm lên."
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

/// Góc quay camera 3D phối cảnh tỉ lệ thực 1:1m trong đấu trường.
enum ArenaCameraPreset: String, Codable, CaseIterable, Identifiable {
    /// Góc nghiêng 54° (FOV 40°, ngang ~15.0m) chuẩn đường giữa Liên Quân Mobile
    case mobaStandard
    /// Góc nghiêng cao 56° (FOV 40°, ngang ~15.8m) nhìn bao quát sông & bụi cỏ dễ căn Hitbox
    case tacticalHigh

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mobaStandard: return "3D Chuẩn Liên Quân (54° · 15m)"
        case .tacticalHigh: return "3D Góc Rộng Chiến Thuật (56° · 15.8m)"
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

/// Lưu trữ cài đặt hiệu năng, góc nhìn 3D, tướng điều khiển & điều khiển người dùng.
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

    @Published var selectedPlayableHeroID: String {
        didSet { defaults.set(selectedPlayableHeroID, forKey: Keys.selectedPlayableHeroID) }
    }

    @Published var cameraPreset: ArenaCameraPreset {
        didSet { defaults.set(cameraPreset.rawValue, forKey: Keys.cameraPreset) }
    }

    @Published var showEnemyCasterModels: Bool {
        didSet { defaults.set(showEnemyCasterModels, forKey: Keys.showEnemyCasterModels) }
    }

    /// Trang bị Giày Tốc Chạy: `false` = `5.35 m/s` (~380 MS cơ bản), `true` = `6.20 m/s` (~440 MS có giày).
    @Published var bootsSpeedEnabled: Bool {
        didSet { defaults.set(bootsSpeedEnabled, forKey: Keys.bootsSpeedEnabled) }
    }

    /// Bóng đổ mềm Stylized MOBA từ ánh mặt trời (tự động ngắt khi máy ấm / Low Power / chế độ Siêu Mát).
    @Published var softShadowsEnabled: Bool {
        didSet { defaults.set(softShadowsEnabled, forKey: Keys.softShadowsEnabled) }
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
        static let selectedPlayableHeroID = "lqm.selectedPlayableHeroID"
        static let cameraPreset = "lqm.cameraPreset"
        static let showEnemyCasterModels = "lqm.showEnemyCasterModels"
        static let bootsSpeedEnabled = "lqm.bootsSpeedEnabled"
        static let softShadowsEnabled = "lqm.softShadowsEnabled"
    }

    var selectedPlayableHero: PlayableHeroDefinition {
        PlayableHeroDefinition.byID(selectedPlayableHeroID)
    }

    private init() {
        let savedProfile = defaults.string(forKey: Keys.thermalProfile).flatMap(ThermalProfile.init(rawValue:))
        self.thermalProfile = savedProfile ?? .balanced

        self.autoThermalProtection = defaults.object(forKey: Keys.autoThermalProtection) == nil ? true : defaults.bool(forKey: Keys.autoThermalProtection)
        self.oledPureDark = defaults.object(forKey: Keys.oledPureDark) == nil ? true : defaults.bool(forKey: Keys.oledPureDark)
        self.soundEnabled = defaults.object(forKey: Keys.soundEnabled) == nil ? true : defaults.bool(forKey: Keys.soundEnabled)
        self.hapticsEnabled = defaults.object(forKey: Keys.hapticsEnabled) == nil ? false : defaults.bool(forKey: Keys.hapticsEnabled)

        let savedJoy = defaults.string(forKey: Keys.joystickStyle).flatMap(JoystickStyle.init(rawValue:))
        self.joystickStyle = savedJoy ?? .floating

        self.showThermalBadge = defaults.object(forKey: Keys.showThermalBadge) == nil ? true : defaults.bool(forKey: Keys.showThermalBadge)
        self.showHitboxRing = defaults.object(forKey: Keys.showHitboxRing) == nil ? true : defaults.bool(forKey: Keys.showHitboxRing)
        self.selectedPlayableHeroID = defaults.string(forKey: Keys.selectedPlayableHeroID) ?? PlayableHeroDefinition.allPlayable[0].id

        let savedCam = defaults.string(forKey: Keys.cameraPreset).flatMap(ArenaCameraPreset.init(rawValue:))
        self.cameraPreset = savedCam ?? .mobaStandard

        self.showEnemyCasterModels = defaults.object(forKey: Keys.showEnemyCasterModels) == nil ? true : defaults.bool(forKey: Keys.showEnemyCasterModels)
        self.bootsSpeedEnabled = defaults.object(forKey: Keys.bootsSpeedEnabled) == nil ? false : defaults.bool(forKey: Keys.bootsSpeedEnabled)
        self.softShadowsEnabled = defaults.object(forKey: Keys.softShadowsEnabled) == nil ? true : defaults.bool(forKey: Keys.softShadowsEnabled)
    }
}
