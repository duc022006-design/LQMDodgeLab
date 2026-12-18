import UIKit
import SwiftUI

/// Bộ dựng & lưu đệm (cache 1 lần duy nhất trong RAM) Avatar chân dung cho toàn bộ 16 tướng địch + 4 tướng người chơi,
/// kèm bảng tên + thanh máu MOBA treo trên đầu nhân vật 3D.
final class HeroAvatarRenderer {
    static let shared = HeroAvatarRenderer()

    private var avatarCache: [String: UIImage] = [:]
    private var overheadCache: [String: UIImage] = [:]
    private let lock = NSLock()

    private init() {}

    func avatar(for enemy: HeroSkillDefinition, size: CGFloat = 128) -> UIImage {
        cachedAvatar(
            key: "\(enemy.id)_\(Int(size))",
            archetype: enemy.archetype,
            primary: enemy.color.uiColor,
            secondary: UIColor(red: 0.12, green: 0.15, blue: 0.24, alpha: 1.0),
            size: size
        )
    }

    func avatar(for playable: PlayableHeroDefinition, size: CGFloat = 128) -> UIImage {
        cachedAvatar(
            key: "\(playable.id)_\(Int(size))",
            archetype: playable.archetype,
            primary: playable.primaryColor.uiColor,
            secondary: playable.secondaryColor.uiColor,
            size: size
        )
    }

    /// Thanh máu nổi 3D chuẩn Liên Quân Mobile (Avatar tròn bên trái + Tên + Các vạch máu xanh lá / đỏ).
    /// Được cache theo từng mức máu nên KHÔNG vẽ lại trong vòng lặp 60/120 FPS.
    func playerOverheadBar(hero: PlayableHeroDefinition, hp: Int, maxHP: Int, infiniteHP: Bool) -> UIImage {
        let key = "pbar_\(hero.id)_\(hp)_\(maxHP)_\(infiniteHP ? 1 : 0)"
        lock.lock()
        if let existing = overheadCache[key] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let portrait = avatar(for: hero, size: 72)
        let size = CGSize(width: 240, height: 68)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = false

        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext

            // Khung nền tối bo góc kiểu MOBA
            let panelRect = CGRect(x: 44, y: 14, width: 188, height: 42)
            let panelPath = UIBezierPath(roundedRect: panelRect, cornerRadius: 10)
            cg.setFillColor(UIColor(red: 0.04, green: 0.07, blue: 0.12, alpha: 0.88).cgColor)
            cg.addPath(panelPath.cgPath)
            cg.fillPath()

            cg.setStrokeColor(UIColor(red: 0.85, green: 0.72, blue: 0.34, alpha: 0.85).cgColor)
            cg.setLineWidth(1.8)
            cg.addPath(panelPath.cgPath)
            cg.strokePath()

            // Tên tướng người chơi
            let nameAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 13, weight: .heavy),
                .foregroundColor: UIColor.white
            ]
            let titleText = infiniteHP ? "\(hero.name) · ∞" : hero.name
            (titleText as NSString).draw(at: CGPoint(x: 66, y: 17), withAttributes: nameAttrs)

            // Khung thanh máu chia ô xanh lá chuẩn Liên Quân
            let barBg = CGRect(x: 66, y: 36, width: 154, height: 13)
            let barBgPath = UIBezierPath(roundedRect: barBg, cornerRadius: 4)
            cg.setFillColor(UIColor(red: 0.12, green: 0.16, blue: 0.22, alpha: 1.0).cgColor)
            cg.addPath(barBgPath.cgPath)
            cg.fillPath()

            let totalSegs = max(1, maxHP)
            let gap: CGFloat = 3
            let segWidth = (barBg.width - gap * CGFloat(totalSegs - 1)) / CGFloat(totalSegs)
            let activeSegs = infiniteHP ? totalSegs : max(0, min(totalSegs, hp))
            let barColor = infiniteHP
                ? UIColor(red: 0.22, green: 0.88, blue: 1.0, alpha: 1.0)
                : (activeSegs == 1
                    ? UIColor(red: 1.0, green: 0.30, blue: 0.28, alpha: 1.0)
                    : UIColor(red: 0.22, green: 0.90, blue: 0.42, alpha: 1.0))

            for i in 0..<activeSegs {
                let segRect = CGRect(
                    x: barBg.minX + CGFloat(i) * (segWidth + gap),
                    y: barBg.minY + 1,
                    width: segWidth,
                    height: barBg.height - 2
                )
                let segPath = UIBezierPath(roundedRect: segRect, cornerRadius: 2.5)
                cg.setFillColor(barColor.cgColor)
                cg.addPath(segPath.cgPath)
                cg.fillPath()
            }

            // Vẽ Avatar tròn đè lên cạnh trái thanh máu
            portrait.draw(in: CGRect(x: 4, y: 6, width: 56, height: 56))
        }

        lock.lock()
        overheadCache[key] = img
        lock.unlock()
        return img
    }

    /// Bảng Avatar + Tên tướng địch treo trên bóng tướng địch khi xuất hiện tung chiêu ở rìa sân.
    func enemyCasterTag(enemy: HeroSkillDefinition) -> UIImage {
        let key = "etag_\(enemy.id)"
        lock.lock()
        if let existing = overheadCache[key] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let portrait = avatar(for: enemy, size: 68)
        let size = CGSize(width: 210, height: 60)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = false

        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let accent = enemy.color.uiColor

            let panelRect = CGRect(x: 40, y: 12, width: 162, height: 36)
            let panelPath = UIBezierPath(roundedRect: panelRect, cornerRadius: 9)
            cg.setFillColor(UIColor(red: 0.10, green: 0.04, blue: 0.06, alpha: 0.88).cgColor)
            cg.addPath(panelPath.cgPath)
            cg.fillPath()

            cg.setStrokeColor(accent.withAlphaComponent(0.9).cgColor)
            cg.setLineWidth(1.8)
            cg.addPath(panelPath.cgPath)
            cg.strokePath()

            let nameAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 13, weight: .black),
                .foregroundColor: UIColor.white
            ]
            (enemy.heroName as NSString).draw(at: CGPoint(x: 58, y: 15), withAttributes: nameAttrs)

            // Thanh đỏ địch bên dưới
            let redBar = UIBezierPath(roundedRect: CGRect(x: 58, y: 33, width: 130, height: 8), cornerRadius: 3)
            cg.setFillColor(UIColor(red: 0.94, green: 0.24, blue: 0.28, alpha: 1.0).cgColor)
            cg.addPath(redBar.cgPath)
            cg.fillPath()

            portrait.draw(in: CGRect(x: 4, y: 6, width: 48, height: 48))
        }

        lock.lock()
        overheadCache[key] = img
        lock.unlock()
        return img
    }

    // MARK: - CoreGraphics Vector Portrait Generator

    private func cachedAvatar(
        key: String,
        archetype: HeroVisualArchetype,
        primary: UIColor,
        secondary: UIColor,
        size: CGFloat
    ) -> UIImage {
        lock.lock()
        if let hit = avatarCache[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let canvas = CGSize(width: 128, height: 128)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = false

        let rendered = UIGraphicsImageRenderer(size: canvas, format: format).image { ctx in
            let cg = ctx.cgContext
            let center = CGPoint(x: 64, y: 64)
            let clipCircle = UIBezierPath(ovalIn: CGRect(x: 6, y: 6, width: 116, height: 116))

            cg.saveGState()
            cg.addPath(clipCircle.cgPath)
            cg.clip()

            // 1. Nền gradient nguyên tố của tướng
            let darkBg = UIColor(red: 0.05, green: 0.07, blue: 0.13, alpha: 1.0)
            let gradColors = [
                primary.withAlphaComponent(0.92).cgColor,
                secondary.withAlphaComponent(0.95).cgColor,
                darkBg.cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: gradColors, locations: [0.0, 0.58, 1.0]) {
                cg.drawRadialGradient(grad, startCenter: CGPoint(x: 64, y: 44), startRadius: 6, endCenter: center, endRadius: 64, options: [])
            }

            // Vòng hào quang cổ ngữ mờ phía sau đầu tướng
            cg.setStrokeColor(primary.withAlphaComponent(0.35).cgColor)
            cg.setLineWidth(2.0)
            cg.strokeEllipse(in: CGRect(x: 24, y: 20, width: 80, height: 80))

            // 2. Giáp vai & áo choàng chung
            drawShouldersAndArmor(cg: cg, primary: primary, secondary: secondary, archetype: archetype)

            // 3. Khuôn mặt / mặt nạ + Mũ giáp / Tóc / Vũ khí đặc trưng từng vị tướng
            drawHeroPortraitDetails(cg: cg, archetype: archetype, primary: primary)

            cg.restoreGState()

            // 4. Viền kim loại vàng MOBA 2 lớp + vát ngọc trên đỉnh
            cg.setStrokeColor(UIColor(red: 0.10, green: 0.13, blue: 0.20, alpha: 1.0).cgColor)
            cg.setLineWidth(7.0)
            cg.strokeEllipse(in: CGRect(x: 6, y: 6, width: 116, height: 116))

            cg.setStrokeColor(UIColor(red: 0.92, green: 0.78, blue: 0.38, alpha: 1.0).cgColor)
            cg.setLineWidth(3.8)
            cg.strokeEllipse(in: CGRect(x: 6, y: 6, width: 116, height: 116))

            cg.setStrokeColor(primary.withAlphaComponent(0.95).cgColor)
            cg.setLineWidth(1.6)
            cg.strokeEllipse(in: CGRect(x: 11, y: 11, width: 106, height: 106))

            // Ngọc nguyên tố đính đỉnh khung Avatar
            let gem = UIBezierPath()
            gem.move(to: CGPoint(x: 64, y: 1))
            gem.addLine(to: CGPoint(x: 71, y: 8))
            gem.addLine(to: CGPoint(x: 64, y: 15))
            gem.addLine(to: CGPoint(x: 57, y: 8))
            gem.close()
            cg.setFillColor(primary.cgColor)
            cg.addPath(gem.cgPath)
            cg.fillPath()
            cg.setStrokeColor(UIColor.white.cgColor)
            cg.setLineWidth(1.2)
            cg.addPath(gem.cgPath)
            cg.strokePath()
        }

        lock.lock()
        avatarCache[key] = rendered
        lock.unlock()
        return rendered
    }

    private func drawShouldersAndArmor(cg: CGContext, primary: UIColor, secondary: UIColor, archetype: HeroVisualArchetype) {
        let cloak = UIBezierPath()
        cloak.move(to: CGPoint(x: 14, y: 124))
        cloak.addQuadCurve(to: CGPoint(x: 64, y: 78), controlPoint: CGPoint(x: 28, y: 82))
        cloak.addQuadCurve(to: CGPoint(x: 114, y: 124), controlPoint: CGPoint(x: 100, y: 82))
        cloak.close()
        cg.setFillColor(UIColor(red: 0.10, green: 0.12, blue: 0.20, alpha: 0.96).cgColor)
        cg.addPath(cloak.cgPath)
        cg.fillPath()

        // Cầu vai phát sáng hai bên
        for side in [-1.0, 1.0] {
            let p = UIBezierPath()
            let cx = 64.0 + side * 34.0
            p.move(to: CGPoint(x: cx - side * 14, y: 92))
            p.addLine(to: CGPoint(x: cx + side * 16, y: 80))
            p.addLine(to: CGPoint(x: cx + side * 10, y: 108))
            p.close()
            cg.setFillColor(primary.withAlphaComponent(0.75).cgColor)
            cg.addPath(p.cgPath)
            cg.fillPath()
        }

        // Ngọc ngực áo
        cg.setFillColor(UIColor.white.withAlphaComponent(0.9).cgColor)
        cg.fillEllipse(in: CGRect(x: 59, y: 92, width: 10, height: 10))
    }

    private func drawBaseFace(cg: CGContext, skinColor: UIColor) {
        let face = UIBezierPath()
        face.move(to: CGPoint(x: 44, y: 50))
        face.addLine(to: CGPoint(x: 84, y: 50))
        face.addQuadCurve(to: CGPoint(x: 64, y: 85), controlPoint: CGPoint(x: 82, y: 78))
        face.addQuadCurve(to: CGPoint(x: 44, y: 50), controlPoint: CGPoint(x: 46, y: 78))
        face.close()
        cg.setFillColor(skinColor.cgColor)
        cg.addPath(face.cgPath)
        cg.fillPath()
    }

    private func drawGlowingEyes(cg: CGContext, color: UIColor, y: CGFloat = 58) {
        cg.setFillColor(color.cgColor)
        let leftEye = UIBezierPath()
        leftEye.move(to: CGPoint(x: 49, y: y - 1))
        leftEye.addLine(to: CGPoint(x: 59, y: y + 1))
        leftEye.addLine(to: CGPoint(x: 52, y: y + 4))
        leftEye.close()
        cg.addPath(leftEye.cgPath)
        cg.fillPath()

        let rightEye = UIBezierPath()
        rightEye.move(to: CGPoint(x: 79, y: y - 1))
        rightEye.addLine(to: CGPoint(x: 69, y: y + 1))
        rightEye.addLine(to: CGPoint(x: 76, y: y + 4))
        rightEye.close()
        cg.addPath(rightEye.cgPath)
        cg.fillPath()
    }

    private func drawHeroPortraitDetails(cg: CGContext, archetype: HeroVisualArchetype, primary: UIColor) {
        let warmSkin = UIColor(red: 0.94, green: 0.80, blue: 0.70, alpha: 1.0)
        let paleSkin = UIColor(red: 0.92, green: 0.88, blue: 0.94, alpha: 1.0)
        let darkArmor = UIColor(red: 0.16, green: 0.18, blue: 0.26, alpha: 1.0)
        let gold = UIColor(red: 1.0, green: 0.84, blue: 0.30, alpha: 1.0)

        switch archetype {
        case .hornedChainArmor: // Grakk: Mũ giáp sừng sắt + mặt nạ lò lửa + xích đỏ
            drawBaseFace(cg: cg, skinColor: UIColor(red: 0.26, green: 0.24, blue: 0.30, alpha: 1.0))
            // Hai sừng cong hai bên
            for s in [-1.0, 1.0] {
                let horn = UIBezierPath()
                horn.move(to: CGPoint(x: 64 + s * 18, y: 42))
                horn.addQuadCurve(to: CGPoint(x: 64 + s * 42, y: 18), controlPoint: CGPoint(x: 64 + s * 38, y: 42))
                horn.addQuadCurve(to: CGPoint(x: 64 + s * 24, y: 52), controlPoint: CGPoint(x: 64 + s * 34, y: 34))
                horn.close()
                cg.setFillColor(gold.cgColor)
                cg.addPath(horn.cgPath)
                cg.fillPath()
            }
            // Khẩu trang song sắt lò nung
            cg.setFillColor(darkArmor.cgColor)
            cg.fill(CGRect(x: 45, y: 64, width: 38, height: 18))
            cg.setStrokeColor(primary.cgColor)
            cg.setLineWidth(2.2)
            for x in stride(from: CGFloat(50), through: 78, by: 7) {
                cg.move(to: CGPoint(x: x, y: 66))
                cg.addLine(to: CGPoint(x: x, y: 80))
            }
            cg.strokePath()
            drawGlowingEyes(cg: cg, color: primary, y: 56)

        case .flameBandanaFist: // Raz: Tóc lửa dựng + băng đô đỏ vàng
            drawBaseFace(cg: cg, skinColor: UIColor(red: 0.80, green: 0.58, blue: 0.44, alpha: 1.0))
            let hair = UIBezierPath()
            hair.move(to: CGPoint(x: 40, y: 48))
            hair.addLine(to: CGPoint(x: 34, y: 26))
            hair.addLine(to: CGPoint(x: 52, y: 34))
            hair.addLine(to: CGPoint(x: 64, y: 14))
            hair.addLine(to: CGPoint(x: 78, y: 34))
            hair.addLine(to: CGPoint(x: 94, y: 24))
            hair.addLine(to: CGPoint(x: 88, y: 48))
            hair.close()
            cg.setFillColor(primary.cgColor)
            cg.addPath(hair.cgPath)
            cg.fillPath()
            // Băng trán chiến binh
            cg.setFillColor(gold.cgColor)
            cg.fill(CGRect(x: 42, y: 44, width: 44, height: 7))
            drawGlowingEyes(cg: cg, color: .white, y: 58)

        case .hoodedSniperVisor: // Elsu: Mũ trùm xạ thủ + kính ngắm hồng tâm đỏ bên mắt phải
            drawBaseFace(cg: cg, skinColor: warmSkin)
            let hood = UIBezierPath()
            hood.move(to: CGPoint(x: 34, y: 76))
            hood.addQuadCurve(to: CGPoint(x: 64, y: 18), controlPoint: CGPoint(x: 36, y: 26))
            hood.addQuadCurve(to: CGPoint(x: 94, y: 76), controlPoint: CGPoint(x: 92, y: 26))
            hood.addLine(to: CGPoint(x: 84, y: 50))
            hood.addLine(to: CGPoint(x: 64, y: 42))
            hood.addLine(to: CGPoint(x: 44, y: 50))
            hood.close()
            cg.setFillColor(UIColor(red: 0.20, green: 0.12, blue: 0.16, alpha: 1.0).cgColor)
            cg.addPath(hood.cgPath)
            cg.fillPath()
            // Kính ngắm laser đỏ bên mắt phải
            cg.setFillColor(primary.cgColor)
            cg.fillEllipse(in: CGRect(x: 67, y: 52, width: 15, height: 15))
            cg.setStrokeColor(UIColor.white.cgColor)
            cg.setLineWidth(1.5)
            cg.strokeEllipse(in: CGRect(x: 67, y: 52, width: 15, height: 15))
            drawGlowingEyes(cg: cg, color: .white, y: 58)

        case .fairyButterfly: // Krixi: Cánh bướm hồng phát sáng + râu tiên nữ
            for s in [-1.0, 1.0] {
                let wing = UIBezierPath()
                wing.move(to: CGPoint(x: 64 + s * 16, y: 66))
                wing.addQuadCurve(to: CGPoint(x: 64 + s * 50, y: 34), controlPoint: CGPoint(x: 64 + s * 44, y: 24))
                wing.addQuadCurve(to: CGPoint(x: 64 + s * 22, y: 82), controlPoint: CGPoint(x: 64 + s * 52, y: 72))
                wing.close()
                cg.setFillColor(primary.withAlphaComponent(0.72).cgColor)
                cg.addPath(wing.cgPath)
                cg.fillPath()
            }
            drawBaseFace(cg: cg, skinColor: warmSkin)
            // Tóc hồng & vương miện lá
            cg.setFillColor(primary.cgColor)
            cg.fillEllipse(in: CGRect(x: 40, y: 26, width: 48, height: 30))
            drawGlowingEyes(cg: cg, color: UIColor(red: 0.3, green: 0.95, blue: 0.75, alpha: 1.0), y: 58)

        case .darkHornedMask: // Natalya: Vương miện sừng hắc ám + mắt lục bảo ma quái
            drawBaseFace(cg: cg, skinColor: paleSkin)
            let helm = UIBezierPath()
            helm.move(to: CGPoint(x: 38, y: 54))
            helm.addLine(to: CGPoint(x: 28, y: 18))
            helm.addLine(to: CGPoint(x: 52, y: 38))
            helm.addLine(to: CGPoint(x: 64, y: 22))
            helm.addLine(to: CGPoint(x: 76, y: 38))
            helm.addLine(to: CGPoint(x: 100, y: 18))
            helm.addLine(to: CGPoint(x: 90, y: 54))
            helm.close()
            cg.setFillColor(darkArmor.cgColor)
            cg.addPath(helm.cgPath)
            cg.fillPath()
            drawGlowingEyes(cg: cg, color: primary, y: 58)

        case .frostTiara: // Điêu Thuyền: Vương miện pha lê băng tuyết
            drawBaseFace(cg: cg, skinColor: paleSkin)
            // Tóc xanh băng hai bên
            cg.setFillColor(UIColor(red: 0.18, green: 0.48, blue: 0.78, alpha: 1.0).cgColor)
            cg.fillEllipse(in: CGRect(x: 38, y: 28, width: 52, height: 28))
            // Trâm pha lê tuyết 3 đỉnh
            for dx in [-14.0, 0.0, 14.0] {
                let h = dx == 0 ? 18.0 : 26.0
                let crystal = UIBezierPath()
                crystal.move(to: CGPoint(x: 64 + dx, y: h))
                crystal.addLine(to: CGPoint(x: 64 + dx + 6, y: 38))
                crystal.addLine(to: CGPoint(x: 64 + dx - 6, y: 38))
                crystal.close()
                cg.setFillColor(primary.cgColor)
                cg.addPath(crystal.cgPath)
                cg.fillPath()
            }
            drawGlowingEyes(cg: cg, color: primary, y: 58)

        case .thunderCrown: // Tulen: Tóc bạch kim + ấn sấm sét giữa trán
            drawBaseFace(cg: cg, skinColor: warmSkin)
            let hair = UIBezierPath()
            hair.move(to: CGPoint(x: 38, y: 52))
            hair.addLine(to: CGPoint(x: 34, y: 28))
            hair.addLine(to: CGPoint(x: 50, y: 34))
            hair.addLine(to: CGPoint(x: 64, y: 18))
            hair.addLine(to: CGPoint(x: 78, y: 34))
            hair.addLine(to: CGPoint(x: 94, y: 28))
            hair.addLine(to: CGPoint(x: 90, y: 52))
            hair.close()
            cg.setFillColor(UIColor(red: 0.88, green: 0.93, blue: 1.0, alpha: 1.0).cgColor)
            cg.addPath(hair.cgPath)
            cg.fillPath()
            // Ấn lôi điện
            cg.setFillColor(primary.cgColor)
            cg.fillEllipse(in: CGRect(x: 60, y: 44, width: 8, height: 10))
            drawGlowingEyes(cg: cg, color: primary, y: 59)

        case .solarArcherHalo: // Yorn: Vòng hào quang mặt trời vàng rực sau đầu
            cg.setStrokeColor(gold.cgColor)
            cg.setLineWidth(4.0)
            cg.strokeEllipse(in: CGRect(x: 28, y: 16, width: 72, height: 72))
            drawBaseFace(cg: cg, skinColor: warmSkin)
            cg.setFillColor(gold.cgColor)
            cg.fillEllipse(in: CGRect(x: 42, y: 26, width: 44, height: 26))
            drawGlowingEyes(cg: cg, color: gold, y: 58)

        case .goldenKingCrown: // Gildur: Vương miện hoàng kim + râu quai nón vàng
            drawBaseFace(cg: cg, skinColor: warmSkin)
            // Vương miện vua
            let crown = UIBezierPath()
            crown.move(to: CGPoint(x: 40, y: 46))
            crown.addLine(to: CGPoint(x: 40, y: 24))
            crown.addLine(to: CGPoint(x: 52, y: 34))
            crown.addLine(to: CGPoint(x: 64, y: 18))
            crown.addLine(to: CGPoint(x: 76, y: 34))
            crown.addLine(to: CGPoint(x: 88, y: 24))
            crown.addLine(to: CGPoint(x: 88, y: 46))
            crown.close()
            cg.setFillColor(gold.cgColor)
            cg.addPath(crown.cgPath)
            cg.fillPath()
            // Râu vàng đặc trưng Gildur
            let beard = UIBezierPath(ovalIn: CGRect(x: 48, y: 66, width: 32, height: 22))
            cg.setFillColor(gold.withAlphaComponent(0.9).cgColor)
            cg.addPath(beard.cgPath)
            cg.fillPath()
            drawGlowingEyes(cg: cg, color: .white, y: 56)

        case .nineTailFoxEars: // Liliana: Đôi tai hồ ly trắng-tím + ấn hồ quang trên trán
            for s in [-1.0, 1.0] {
                let ear = UIBezierPath()
                ear.move(to: CGPoint(x: 64 + s * 12, y: 38))
                ear.addLine(to: CGPoint(x: 64 + s * 34, y: 14))
                ear.addLine(to: CGPoint(x: 64 + s * 28, y: 48))
                ear.close()
                cg.setFillColor(UIColor.white.cgColor)
                cg.addPath(ear.cgPath)
                cg.fillPath()

                let inner = UIBezierPath()
                inner.move(to: CGPoint(x: 64 + s * 16, y: 38))
                inner.addLine(to: CGPoint(x: 64 + s * 30, y: 20))
                inner.addLine(to: CGPoint(x: 64 + s * 25, y: 44))
                inner.close()
                cg.setFillColor(primary.cgColor)
                cg.addPath(inner.cgPath)
                cg.fillPath()
            }
            drawBaseFace(cg: cg, skinColor: paleSkin)
            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: CGRect(x: 42, y: 30, width: 44, height: 22))
            drawGlowingEyes(cg: cg, color: primary, y: 58)

        case .jadeImperialFan: // Yue: Trâm ngọc bích hoàng tộc + hai lưỡi trăng khuyết chéo sau lưng
            cg.setStrokeColor(primary.cgColor)
            cg.setLineWidth(3.5)
            cg.strokeEllipse(in: CGRect(x: 22, y: 24, width: 64, height: 64))
            cg.strokeEllipse(in: CGRect(x: 42, y: 24, width: 64, height: 64))
            drawBaseFace(cg: cg, skinColor: paleSkin)
            cg.setFillColor(UIColor(red: 0.12, green: 0.16, blue: 0.24, alpha: 1.0).cgColor)
            cg.fillEllipse(in: CGRect(x: 40, y: 26, width: 48, height: 26))
            // Quạt trâm vàng ngọc bích trên đỉnh tóc
            cg.setFillColor(gold.cgColor)
            cg.fillEllipse(in: CGRect(x: 52, y: 18, width: 24, height: 12))
            drawGlowingEyes(cg: cg, color: primary, y: 58)

        case .magmaGoggles: // Iggy: Kính bảo hộ giả kim lửa trên trán + tóc đỏ đen
            drawBaseFace(cg: cg, skinColor: paleSkin)
            cg.setFillColor(UIColor(red: 0.16, green: 0.12, blue: 0.16, alpha: 1.0).cgColor)
            cg.fillEllipse(in: CGRect(x: 38, y: 24, width: 52, height: 28))
            // Cặp kính giả kim cam rực trên trán
            cg.setFillColor(primary.cgColor)
            cg.fillEllipse(in: CGRect(x: 45, y: 32, width: 16, height: 14))
            cg.fillEllipse(in: CGRect(x: 67, y: 32, width: 16, height: 14))
            cg.setStrokeColor(gold.cgColor)
            cg.setLineWidth(2.0)
            cg.strokeEllipse(in: CGRect(x: 45, y: 32, width: 16, height: 14))
            cg.strokeEllipse(in: CGRect(x: 67, y: 32, width: 16, height: 14))
            drawGlowingEyes(cg: cg, color: primary, y: 59)

        case .desertHoodDagger: // Murad: Khăn bịt mặt sát thủ sa mạc + mũ trùm tím bạc
            drawBaseFace(cg: cg, skinColor: warmSkin)
            let hood = UIBezierPath(ovalIn: CGRect(x: 36, y: 20, width: 56, height: 40))
            cg.setFillColor(UIColor(red: 0.88, green: 0.88, blue: 0.95, alpha: 1.0).cgColor)
            cg.addPath(hood.cgPath)
            cg.fillPath()
            // Khăn che nửa dưới khuôn mặt
            let mask = UIBezierPath()
            mask.move(to: CGPoint(x: 44, y: 63))
            mask.addLine(to: CGPoint(x: 84, y: 63))
            mask.addLine(to: CGPoint(x: 64, y: 88))
            mask.close()
            cg.setFillColor(UIColor(red: 0.22, green: 0.18, blue: 0.38, alpha: 1.0).cgColor)
            cg.addPath(mask.cgPath)
            cg.fillPath()
            drawGlowingEyes(cg: cg, color: primary, y: 56)

        case .astrolabeRingMage: // Dirak: Vòng thiên văn vàng lơ lửng sau lưng
            cg.setStrokeColor(gold.cgColor)
            cg.setLineWidth(4.5)
            cg.strokeEllipse(in: CGRect(x: 20, y: 18, width: 88, height: 88))
            drawBaseFace(cg: cg, skinColor: paleSkin)
            cg.setFillColor(gold.cgColor)
            cg.fillEllipse(in: CGRect(x: 42, y: 26, width: 44, height: 24))
            drawGlowingEyes(cg: cg, color: primary, y: 58)

        case .magneticDarkCrown: // Lorion: Vương miện điện từ đen + cầu lôi cầu tím bên cạnh
            drawBaseFace(cg: cg, skinColor: paleSkin)
            cg.setFillColor(darkArmor.cgColor)
            cg.fill(CGRect(x: 42, y: 24, width: 44, height: 22))
            cg.setFillColor(primary.cgColor)
            cg.fillEllipse(in: CGRect(x: 88, y: 34, width: 18, height: 18))
            drawGlowingEyes(cg: cg, color: primary, y: 58)

        case .divineBlindfoldHalo: // Ilumia: Dải băng bịt mắt thần thánh + vương miện nữ thần ánh sáng
            cg.setStrokeColor(gold.cgColor)
            cg.setLineWidth(3.0)
            cg.strokeEllipse(in: CGRect(x: 26, y: 16, width: 76, height: 76))
            drawBaseFace(cg: cg, skinColor: paleSkin)
            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: CGRect(x: 40, y: 26, width: 48, height: 26))
            // Dải lụa vàng che mắt thần thánh
            cg.setFillColor(gold.cgColor)
            cg.fill(CGRect(x: 43, y: 53, width: 42, height: 9))

        // MARK: - 4 Tướng Người Chơi Điều Khiển
        case .twinCyberBlades: // Nakroth: Giáp mặt nạ phán xét + song đao xanh ngọc phát sáng
            drawBaseFace(cg: cg, skinColor: darkArmor)
            // Sừng giáp công nghệ chữ V xanh ngọc
            let visor = UIBezierPath()
            visor.move(to: CGPoint(x: 34, y: 34))
            visor.addLine(to: CGPoint(x: 64, y: 56))
            visor.addLine(to: CGPoint(x: 94, y: 34))
            visor.addLine(to: CGPoint(x: 84, y: 26))
            visor.addLine(to: CGPoint(x: 64, y: 44))
            visor.addLine(to: CGPoint(x: 44, y: 26))
            visor.close()
            cg.setFillColor(primary.cgColor)
            cg.addPath(visor.cgPath)
            cg.fillPath()
            drawGlowingEyes(cg: cg, color: .white, y: 60)

        case .twinPistolBeret: // Violet: Mũ nồi xạ thủ tím vàng + kính gọng vàng
            drawBaseFace(cg: cg, skinColor: warmSkin)
            let beret = UIBezierPath(ovalIn: CGRect(x: 34, y: 20, width: 58, height: 30))
            cg.setFillColor(primary.cgColor)
            cg.addPath(beret.cgPath)
            cg.fillPath()
            cg.setFillColor(gold.cgColor)
            cg.fillEllipse(in: CGRect(x: 59, y: 27, width: 10, height: 10))
            drawGlowingEyes(cg: cg, color: primary, y: 58)

        case .ninjaShurikenScarf: // Hayate: Mặt nạ ninja tử thần bạc-đỏ + phi tiêu sau lưng
            drawBaseFace(cg: cg, skinColor: darkArmor)
            // Tóc bạc lệch + khăn choàng đỏ
            cg.setFillColor(UIColor(red: 0.90, green: 0.92, blue: 0.96, alpha: 1.0).cgColor)
            cg.fillEllipse(in: CGRect(x: 40, y: 22, width: 48, height: 28))
            cg.setFillColor(primary.cgColor)
            cg.fill(CGRect(x: 42, y: 66, width: 44, height: 18))
            drawGlowingEyes(cg: cg, color: primary, y: 56)

        case .angelGoldenWings: // Lauriel: Đôi cánh thiên sứ vàng rực + mũ trùm trắng hoàng kim
            for s in [-1.0, 1.0] {
                let wing = UIBezierPath()
                wing.move(to: CGPoint(x: 64 + s * 18, y: 74))
                wing.addQuadCurve(to: CGPoint(x: 64 + s * 54, y: 24), controlPoint: CGPoint(x: 64 + s * 46, y: 28))
                wing.addQuadCurve(to: CGPoint(x: 64 + s * 28, y: 88), controlPoint: CGPoint(x: 64 + s * 52, y: 68))
                wing.close()
                cg.setFillColor(gold.withAlphaComponent(0.85).cgColor)
                cg.addPath(wing.cgPath)
                cg.fillPath()
            }
            drawBaseFace(cg: cg, skinColor: warmSkin)
            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: CGRect(x: 38, y: 22, width: 52, height: 30))
            drawGlowingEyes(cg: cg, color: gold, y: 58)
        }
    }
}

/// View hiển thị Avatar tướng sắc nét dùng chung cho mọi màn hình SwiftUI (Menu, Chọn Tướng, Bảng Xếp Hạng, HUD).
struct HeroAvatarView: View {
    let image: UIImage
    var size: CGFloat = 44

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(Circle())
    }
}
