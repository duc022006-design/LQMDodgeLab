import Foundation
import simd

/// Các dạng hình học chiêu thức 3D trong đấu trường.
enum SkillPattern: String, Codable, CaseIterable, Hashable {
    /// Đạn 3D bay thẳng tốc độ cao (Grakk xích, Raz cầu lửa, Yorn tên thần)
    case linearShot
    /// Ngắm tia laser đỏ 3D khóa mục tiêu rồi bắn đạn siêu tốc (Elsu)
    case sniperLock
    /// Đạn 3D bay đi rồi quay ngược về vị trí tướng tung chiêu (Krixi)
    case boomerang
    /// Bắn chùm 3 luồng đạn 3D hình quạt hoặc hội tụ (Tulen, Natalya)
    case multiFan
    /// Vòng ma trận dưới mặt đất 3D rồi cột băng/ánh sáng trồi lên (Điêu Thuyền, Ilumia)
    case delayedCircle
    /// Chuỗi 3 quả cầu lửa 3D nổ liên tiếp đuổi theo hướng chạy (Iggy)
    case mortarChain
    /// Đạn 3D bay tới điểm đích rồi nổ vòm cầu năng lượng (Gildur, Liliana)
    case explosiveOrb
    /// Hành lang kiếm khí / sóng năng lượng 3D quét dọc mặt đất (Murad, Dirak)
    case corridorSweep
    /// Hai lưỡi cắt bán nguyệt 3D uốn cong giao nhau tại tiêu điểm (Yue)
    case twinScissorArc
    /// Lôi cầu 3D lơ lửng phát xung điện từ mở rộng (Lorion)
    case pulseOrb
}

/// Kiểu đặc trưng tạo hình Avatar chân dung & mô hình 3D cho từng tướng.
enum HeroVisualArchetype: String, Codable, Hashable {
    case hornedChainArmor   // Grakk
    case flameBandanaFist   // Raz
    case hoodedSniperVisor  // Elsu
    case fairyButterfly     // Krixi
    case darkHornedMask     // Natalya
    case frostTiara         // Điêu Thuyền
    case thunderCrown       // Tulen
    case solarArcherHalo    // Yorn
    case goldenKingCrown    // Gildur
    case nineTailFoxEars    // Liliana
    case jadeImperialFan    // Yue
    case magmaGoggles       // Iggy
    case desertHoodDagger   // Murad
    case astrolabeRingMage  // Dirak
    case magneticDarkCrown  // Lorion
    case divineBlindfoldHalo // Ilumia
    // Playable champions
    case twinPistolBeret    // Violet
    case twinCyberBlades    // Nakroth
    case ninjaShurikenScarf // Hayate
    case angelGoldenWings   // Lauriel
}

/// Màu sắc tối ưu tương phản cao trên nền đấu trường 3D.
struct SkillColorRGBA: Codable, Hashable {
    let r: Double
    let g: Double
    let b: Double
    let a: Double

    static let hookRed       = SkillColorRGBA(r: 0.96, g: 0.28, b: 0.34, a: 1.0)
    static let arcaneGreen   = SkillColorRGBA(r: 0.18, g: 0.92, b: 0.54, a: 1.0)
    static let snipeCrimson  = SkillColorRGBA(r: 1.00, g: 0.18, b: 0.22, a: 1.0)
    static let fireOrange    = SkillColorRGBA(r: 1.00, g: 0.52, b: 0.14, a: 1.0)
    static let spiritViolet  = SkillColorRGBA(r: 0.74, g: 0.40, b: 1.00, a: 1.0)
    static let butterflyPink = SkillColorRGBA(r: 1.00, g: 0.42, b: 0.78, a: 1.0)
    static let frostCyan     = SkillColorRGBA(r: 0.24, g: 0.86, blue: 1.00, a: 1.0)
    static let thunderBlue   = SkillColorRGBA(r: 0.28, g: 0.64, blue: 1.00, a: 1.0)
    static let solarGold     = SkillColorRGBA(r: 1.00, g: 0.82, blue: 0.20, a: 1.0)
    static let shadowIndigo  = SkillColorRGBA(r: 0.56, g: 0.46, blue: 1.00, a: 1.0)
    static let emeraldBlade  = SkillColorRGBA(r: 0.16, g: 0.92, blue: 0.74, a: 1.0)
    static let floralGold    = SkillColorRGBA(r: 0.98, g: 0.78, blue: 0.36, a: 1.0)

    init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    init(r: Double, g: Double, blue: Double, a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = blue
        self.a = a
    }
}

/// 4 Vị tướng 3D người chơi có thể chọn điều khiển trong đấu trường.
struct PlayableHeroDefinition: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let title: String
    let roleTag: String
    let dashSkillName: String
    let archetype: HeroVisualArchetype
    let primaryColor: SkillColorRGBA
    let secondaryColor: SkillColorRGBA

    static let allPlayable: [PlayableHeroDefinition] = [
        PlayableHeroDefinition(
            id: "player_nakroth",
            name: "Nakroth",
            title: "Lưỡi Đao Phán Xét",
            roleTag: "Sát Thủ",
            dashSkillName: "Bồi Thẩm Đoàn",
            archetype: .twinCyberBlades,
            primaryColor: SkillColorRGBA(r: 0.18, g: 0.88, b: 1.0),
            secondaryColor: SkillColorRGBA(r: 0.12, g: 0.24, b: 0.48)
        ),
        PlayableHeroDefinition(
            id: "player_violet",
            name: "Violet",
            title: "Tay Súng Quả Cảm",
            roleTag: "Xạ Thủ",
            dashSkillName: "Đạn Xuyên Thấu",
            archetype: .twinPistolBeret,
            primaryColor: SkillColorRGBA(r: 0.72, g: 0.44, b: 1.0),
            secondaryColor: SkillColorRGBA(r: 1.0, g: 0.78, b: 0.28)
        ),
        PlayableHeroDefinition(
            id: "player_hayate",
            name: "Hayate",
            title: "Tử Thần Ngân Hà",
            roleTag: "Xạ Thủ",
            dashSkillName: "Ảnh Biến",
            archetype: .ninjaShurikenScarf,
            primaryColor: SkillColorRGBA(r: 0.94, g: 0.26, b: 0.38),
            secondaryColor: SkillColorRGBA(r: 0.22, g: 0.25, b: 0.38)
        ),
        PlayableHeroDefinition(
            id: "player_lauriel",
            name: "Lauriel",
            title: "Đại Thiên Sứ",
            roleTag: "Pháp Sư",
            dashSkillName: "Đôi Cánh Thuần Khiết",
            archetype: .angelGoldenWings,
            primaryColor: SkillColorRGBA(r: 1.0, g: 0.84, b: 0.30),
            secondaryColor: SkillColorRGBA(r: 0.92, g: 0.95, b: 1.0)
        )
    ]

    static func byID(_ id: String) -> PlayableHeroDefinition {
        allPlayable.first(where: { $0.id == id }) ?? allPlayable[0]
    }
}

/// Định nghĩa 16 vị tướng địch & chiêu thức 3D tiêu biểu để luyện phản xạ né chiêu.
struct HeroSkillDefinition: Identifiable, Codable, Hashable {
    let id: String
    let heroName: String
    let skillName: String
    let roleTag: String
    let tip: String
    let pattern: SkillPattern
    let archetype: HeroVisualArchetype
    let color: SkillColorRGBA
    /// Thời gian hiện vạch cảnh báo & mô hình tướng địch gồng chiêu (giây)
    let telegraphDuration: Float
    /// Tốc độ bay chuẩn (đơn vị sân/giây)
    let projectileSpeed: Float
    /// Bán kính hoặc nửa bề rộng vùng sát thương
    let hitRadius: Float
    /// Độ khó cơ bản (1 = Cơ bản, 2 = Trung bình, 3 = Khó)
    let difficultyTier: Int
    /// Điểm cộng khi né thành công
    let baseScore: Int

    static let allSixteen: [HeroSkillDefinition] = [
        HeroSkillDefinition(
            id: "grakk_hook",
            heroName: "Grakk",
            skillName: "Xích Ma Quái",
            roleTag: "Trợ Thủ",
            tip: "Di chuyển vuông góc với hướng móc xích của Grakk, đừng chạy lùi thẳng hàng.",
            pattern: .linearShot,
            archetype: .hornedChainArmor,
            color: .hookRed,
            telegraphDuration: 0.48,
            projectileSpeed: 540,
            hitRadius: 17,
            difficultyTier: 1,
            baseScore: 25
        ),
        HeroSkillDefinition(
            id: "raz_fireball",
            heroName: "Raz",
            skillName: "Cú Đấm Chân Không",
            roleTag: "Pháp Sư",
            tip: "Cầu lửa 3D to và bay nhanh, giữ khoảng cách xa bóng Raz để kịp lách.",
            pattern: .linearShot,
            archetype: .flameBandanaFist,
            color: .fireOrange,
            telegraphDuration: 0.36,
            projectileSpeed: 480,
            hitRadius: 23,
            difficultyTier: 1,
            baseScore: 20
        ),
        HeroSkillDefinition(
            id: "elsu_snipe",
            heroName: "Elsu",
            skillName: "Viễn Trình Kích",
            roleTag: "Xạ Thủ",
            tip: "Tia laser đỏ của Elsu sẽ khóa cứng ngay trước khi nổ súng — ngoặt gấp hoặc Tốc Biến đúng nhịp!",
            pattern: .sniperLock,
            archetype: .hoodedSniperVisor,
            color: .snipeCrimson,
            telegraphDuration: 0.92,
            projectileSpeed: 1180,
            hitRadius: 14,
            difficultyTier: 3,
            baseScore: 45
        ),
        HeroSkillDefinition(
            id: "krixi_butterfly",
            heroName: "Krixi",
            skillName: "Bướm Ảo",
            roleTag: "Pháp Sư",
            tip: "Cánh bướm bay đi rồi quay ngược về vị trí Krixi! Tránh bước lại vào đường bay cũ.",
            pattern: .boomerang,
            archetype: .fairyButterfly,
            color: .butterflyPink,
            telegraphDuration: 0.34,
            projectileSpeed: 420,
            hitRadius: 20,
            difficultyTier: 2,
            baseScore: 35
        ),
        HeroSkillDefinition(
            id: "natalya_bolts",
            heroName: "Natalya",
            skillName: "Ác Quỷ Hội Tụ",
            roleTag: "Pháp Sư",
            tip: "Chùm 3 bóng ma hẹp, lách hẳn ra rìa ngoài thay vì đứng giữa khe.",
            pattern: .multiFan,
            archetype: .darkHornedMask,
            color: .arcaneGreen,
            telegraphDuration: 0.42,
            projectileSpeed: 460,
            hitRadius: 14,
            difficultyTier: 2,
            baseScore: 30
        ),
        HeroSkillDefinition(
            id: "dieuthuyen_freeze",
            heroName: "Điêu Thuyền",
            skillName: "Tuyết Liên",
            roleTag: "Pháp Sư",
            tip: "Vòng ma trận băng dưới mặt đất có độ trễ rõ ràng, chạy thẳng ra mép vòng trước khi trụ băng trồi lên.",
            pattern: .delayedCircle,
            archetype: .frostTiara,
            color: .frostCyan,
            telegraphDuration: 0.85,
            projectileSpeed: 0,
            hitRadius: 56,
            difficultyTier: 1,
            baseScore: 25
        ),
        HeroSkillDefinition(
            id: "tulen_lightning",
            heroName: "Tulen",
            skillName: "Lôi Quang",
            roleTag: "Pháp Sư",
            tip: "3 luồng sét tỏa hình quạt rộng; giữ cự ly trung bình sẽ dễ lọt vào khoảng trống giữa 2 tia.",
            pattern: .multiFan,
            archetype: .thunderCrown,
            color: .thunderBlue,
            telegraphDuration: 0.36,
            projectileSpeed: 500,
            hitRadius: 14,
            difficultyTier: 2,
            baseScore: 30
        ),
        HeroSkillDefinition(
            id: "yorn_arrow",
            heroName: "Yorn",
            skillName: "Tên Thần",
            roleTag: "Xạ Thủ",
            tip: "Tên thần ánh sáng xuyên dọc toàn đấu trường, chú ý bóng Yorn phát sáng ở rìa sân.",
            pattern: .linearShot,
            archetype: .solarArcherHalo,
            color: .solarGold,
            telegraphDuration: 0.50,
            projectileSpeed: 640,
            hitRadius: 21,
            difficultyTier: 2,
            baseScore: 30
        ),
        HeroSkillDefinition(
            id: "gildur_goldblast",
            heroName: "Gildur",
            skillName: "Vụ Nổ Vàng",
            roleTag: "Trợ Thủ",
            tip: "Đạn vàng nổ lan rộng tại vòng đích! Tránh đứng gần tâm điểm nổ cuối đường bay.",
            pattern: .explosiveOrb,
            archetype: .goldenKingCrown,
            color: .solarGold,
            telegraphDuration: 0.40,
            projectileSpeed: 450,
            hitRadius: 50,
            difficultyTier: 2,
            baseScore: 35
        ),
        HeroSkillDefinition(
            id: "liliana_orb",
            heroName: "Liliana",
            skillName: "Hồ Quang Đạn",
            roleTag: "Pháp Sư",
            tip: "Quả cầu hồ ly nổ vòm năng lượng tím lớn ở cuối — cắt ngang sớm khỏi vùng vòng tròn.",
            pattern: .explosiveOrb,
            archetype: .nineTailFoxEars,
            color: .spiritViolet,
            telegraphDuration: 0.42,
            projectileSpeed: 360,
            hitRadius: 58,
            difficultyTier: 2,
            baseScore: 35
        ),
        HeroSkillDefinition(
            id: "yue_scissor",
            heroName: "Yue",
            skillName: "Cắt Không Gian",
            roleTag: "Pháp Sư",
            tip: "Hai lưỡi cắt ngọc bích cong hội tụ tại tâm điểm — bước vào khoảng rỗng bên trong hoặc lùi khỏi giao điểm!",
            pattern: .twinScissorArc,
            archetype: .jadeImperialFan,
            color: .emeraldBlade,
            telegraphDuration: 0.56,
            projectileSpeed: 510,
            hitRadius: 15,
            difficultyTier: 3,
            baseScore: 50
        ),
        HeroSkillDefinition(
            id: "iggy_mortar",
            heroName: "Iggy",
            skillName: "Hỏa Bộc",
            roleTag: "Pháp Sư",
            tip: "Chuỗi 3 bom lửa dội liên hoàn theo hướng chạy — bẻ góc 90 độ ngay sau nhịp đầu.",
            pattern: .mortarChain,
            archetype: .magmaGoggles,
            color: .fireOrange,
            telegraphDuration: 0.68,
            projectileSpeed: 0,
            hitRadius: 44,
            difficultyTier: 3,
            baseScore: 40
        ),
        HeroSkillDefinition(
            id: "murad_corridor",
            heroName: "Murad",
            skillName: "Ảo Ảnh Trảm",
            roleTag: "Sát Thủ",
            tip: "Vệt kiếm khí không gian quét dọc hành lang rất nhanh, dùng Lướt hoặc bước ngang tức thì.",
            pattern: .corridorSweep,
            archetype: .desertHoodDagger,
            color: .shadowIndigo,
            telegraphDuration: 0.62,
            projectileSpeed: 0,
            hitRadius: 28,
            difficultyTier: 2,
            baseScore: 35
        ),
        HeroSkillDefinition(
            id: "dirak_wave",
            heroName: "Dirak",
            skillName: "Thiên Hỏa Trận",
            roleTag: "Pháp Sư",
            tip: "Tường sóng thiên hỏa rộng quét ngang mặt sân, dùng Tốc Biến hoặc Băng Sương nếu bị khóa góc.",
            pattern: .corridorSweep,
            archetype: .astrolabeRingMage,
            color: .thunderBlue,
            telegraphDuration: 0.72,
            projectileSpeed: 0,
            hitRadius: 34,
            difficultyTier: 3,
            baseScore: 40
        ),
        HeroSkillDefinition(
            id: "lorion_orb",
            heroName: "Lorion",
            skillName: "Lôi Cầu",
            roleTag: "Pháp Sư",
            tip: "Cầu từ trường đen lơ lửng rồi giật sét vùng rộng — chạy khỏi vòng điện trước khi lấp đầy.",
            pattern: .pulseOrb,
            archetype: .magneticDarkCrown,
            color: .spiritViolet,
            telegraphDuration: 0.88,
            projectileSpeed: 0,
            hitRadius: 64,
            difficultyTier: 2,
            baseScore: 35
        ),
        HeroSkillDefinition(
            id: "ilumia_global",
            heroName: "Ilumia",
            skillName: "Thần Trận",
            roleTag: "Pháp Sư",
            tip: "Cột sáng thần trận giáng thẳng xuống vị trí chân bạn — di chuyển đều tay sẽ luôn thoát vòng.",
            pattern: .delayedCircle,
            archetype: .divineBlindfoldHalo,
            color: .floralGold,
            telegraphDuration: 0.78,
            projectileSpeed: 0,
            hitRadius: 48,
            difficultyTier: 2,
            baseScore: 30
        )
    ]

    static func byID(_ id: String) -> HeroSkillDefinition? {
        allSixteen.first(where: { $0.id == id })
    }
}
