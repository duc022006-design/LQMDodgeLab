import Foundation
import simd

/// Các dạng hình học chiêu thức cần luyện né trong đấu trường.
enum SkillPattern: String, Codable, CaseIterable, Hashable {
    /// Đạn bay thẳng tốc độ cao (Grakk, Raz, Yorn, Florentino)
    case linearShot
    /// Ngắm laser khóa mục tiêu rồi bắn siêu nhanh (Elsu)
    case sniperLock
    /// Đạn bay đi rồi quay ngược về vị trí xuất phát (Krixi)
    case boomerang
    /// Bắn chùm nhiều tia hình quạt hoặc hội tụ (Tulen, Natalya)
    case multiFan
    /// Cảnh báo vòng tròn dưới đất rồi nổ sau độ trễ (Điêu Thuyền, Ilumia)
    case delayedCircle
    /// Chuỗi 3 vòng nổ liên tiếp dọc hướng di chuyển (Iggy)
    case mortarChain
    /// Đạn bay tới điểm đích rồi nổ lan vòng tròn (Gildur, Liliana)
    case explosiveOrb
    /// Hành lang chữ nhật cảnh báo rồi quét sóng/chém nhanh (Murad, Dirak)
    case corridorSweep
    /// Hai lưỡi cắt cong giao nhau tại tiêu điểm (Yue)
    case twinScissorArc
    /// Quả cầu đặt xuống rồi phát sóng xung kích mở rộng (Lorion)
    case pulseOrb
}

/// Màu sắc tối ưu cho màn hình OLED (tương phản cao trên nền tối, dễ nhận diện ngoại vi).
struct SkillColorRGBA: Codable, Hashable {
    let r: Double
    let g: Double
    let b: Double
    let a: Double

    static let hookRed      = SkillColorRGBA(r: 0.96, g: 0.30, b: 0.36, a: 1.0)
    static let arcaneGreen  = SkillColorRGBA(r: 0.22, g: 0.92, b: 0.56, a: 1.0)
    static let snipeCrimson = SkillColorRGBA(r: 1.00, g: 0.20, b: 0.24, a: 1.0)
    static let fireOrange   = SkillColorRGBA(r: 1.00, g: 0.54, b: 0.16, a: 1.0)
    static let spiritViolet = SkillColorRGBA(r: 0.72, g: 0.42, b: 1.00, a: 1.0)
    static let butterflyPink = SkillColorRGBA(r: 1.00, g: 0.44, b: 0.78, a: 1.0)
    static let frostCyan    = SkillColorRGBA(r: 0.26, g: 0.85, b: 1.00, a: 1.0)
    static let thunderBlue  = SkillColorRGBA(r: 0.30, g: 0.65, b: 1.00, a: 1.0)
    static let solarGold    = SkillColorRGBA(r: 1.00, g: 0.82, b: 0.22, a: 1.0)
    static let shadowIndigo = SkillColorRGBA(r: 0.56, g: 0.48, b: 1.00, a: 1.0)
    static let emeraldBlade = SkillColorRGBA(r: 0.20, g: 0.90, b: 0.75, a: 1.0)
    static let floralGold   = SkillColorRGBA(r: 0.98, g: 0.76, b: 0.38, a: 1.0)
}

/// Định nghĩa một vị tướng & chiêu thức tiêu biểu để luyện phản xạ né chiêu.
struct HeroSkillDefinition: Identifiable, Codable, Hashable {
    let id: String
    let heroName: String
    let skillName: String
    let roleTag: String
    let tip: String
    let pattern: SkillPattern
    let color: SkillColorRGBA
    /// Thời gian hiện vạch cảnh báo trước khi chiêu kích hoạt (giây)
    let telegraphDuration: Float
    /// Tốc độ bay chuẩn (pt/s) đối với chiêu dạng đạn
    let projectileSpeed: Float
    /// Bán kính hoặc nửa bề rộng vùng sát thương (pt)
    let hitRadius: Float
    /// Độ khó cơ bản (1 = Cơ bản, 2 = Trung bình, 3 = Khó)
    let difficultyTier: Int
    /// Điểm cộng khi né thành công
    let baseScore: Int

    /// Bộ 16 chiêu thức lấy cảm hứng từ các vị tướng định hướng quen thuộc trong Liên Quân Mobile.
    static let allSixteen: [HeroSkillDefinition] = [
        HeroSkillDefinition(
            id: "grakk_hook",
            heroName: "Grakk",
            skillName: "Xích Ma Quái",
            roleTag: "Trợ Thủ",
            tip: "Di chuyển vuông góc với vạch kéo, đừng chạy lùi thẳng hàng.",
            pattern: .linearShot,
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
            tip: "Cầu lửa to và bay nhanh, giữ khoảng cách để đủ thời gian lách.",
            pattern: .linearShot,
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
            tip: "Tia ngắm đỏ sẽ khóa hướng ngay trước khi bắn — đảo hướng đột ngột lúc tia chớp sáng.",
            pattern: .sniperLock,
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
            tip: "Chú ý lượt bay ngược trở về! Tránh đứng lại trên đường bay cũ.",
            pattern: .boomerang,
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
            tip: "Chùm 3 tia hẹp, lách sang cạnh ngoài thay vì luồn giữa khe hẹp.",
            pattern: .multiFan,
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
            tip: "Vòng băng có độ trễ rõ ràng, đi thẳng ra mép gần nhất ngay khi thấy vòng.",
            pattern: .delayedCircle,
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
            tip: "3 tia sét tỏa hình quạt rộng; giữ cự ly trung bình sẽ dễ lọt khe giữa 2 tia.",
            pattern: .multiFan,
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
            tip: "Mũi tên xuyên toàn bản đồ tốc độ cao, quan sát vạch vàng xuất hiện từ mép đấu trường.",
            pattern: .linearShot,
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
            tip: "Đạn nổ lan rộng tại điểm cuối! Tránh đứng gần vùng kết thúc của đường đạn.",
            pattern: .explosiveOrb,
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
            tip: "Cầu linh lực bay vừa phải nhưng vùng nổ lớn — nên cắt ngang góc sớm.",
            pattern: .explosiveOrb,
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
            tip: "Hai đường cắt cong hội tụ tại tâm điểm — bước vào vùng trống bên trong hoặc lùi khỏi giao điểm!",
            pattern: .twinScissorArc,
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
            tip: "Chuỗi 3 vụ nổ đuổi theo hướng chạy — đổi góc ngoặt 90 độ ngay sau vụ nổ đầu tiên.",
            pattern: .mortarChain,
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
            tip: "Hành lang kiếm khí quét rất nhanh sau khi khóa khung, dùng Lướt hoặc bước ngang tức thì.",
            pattern: .corridorSweep,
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
            tip: "Dải sóng năng lượng rộng quét ngang đấu trường, ưu tiên Lướt hoặc Tốc Biến nếu bị dồn góc.",
            pattern: .corridorSweep,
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
            tip: "Cầu sét đặt gần vị trí bạn rồi phát xung rộng — di chuyển rời khỏi bán kính vòng trước khi đầy.",
            pattern: .pulseOrb,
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
            tip: "Trụ ánh sáng giáng trực tiếp ngay dưới chân bạn — giữ nhịp di chuyển liên tục sẽ né dễ dàng.",
            pattern: .delayedCircle,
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
