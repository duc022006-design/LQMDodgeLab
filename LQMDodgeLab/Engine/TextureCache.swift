import SpriteKit
import UIKit

/// Kho texture Metal được vẽ sẵn 1 lần duy nhất lúc khởi tạo.
/// Thay thế hoàn toàn SKShapeNode & SKEffectNode (hai nguyên nhân chính gây nóng GPU/CPU trên iOS).
final class TextureCache {
    static let shared = TextureCache()

    let playerCore: SKTexture
    let playerHitboxRing: SKTexture
    let invulnerableShield: SKTexture
    let projectileOrb: SKTexture
    let projectileBolt: SKTexture
    let projectileCrescent: SKTexture
    let telegraphCircleRing: SKTexture
    let telegraphCircleFill: SKTexture
    let solidPixel: SKTexture
    let glowRing: SKTexture
    let joystickBase: SKTexture
    let joystickKnob: SKTexture
    let skillButtonOuter: SKTexture
    let skillButtonReadyFill: SKTexture
    let skillButtonCooldownFill: SKTexture

    private var cachedArenaFloor: SKTexture?
    private var cachedArenaSize: CGSize = .zero
    private var cachedArenaPureDark: Bool = true

    private init() {
        playerCore = Self.makePlayerCoreTexture()
        playerHitboxRing = Self.makeRingTexture(diameter: 64, lineWidth: 2.5, strokeAlpha: 0.72, dashed: false)
        invulnerableShield = Self.makeInvulnerableShieldTexture()
        projectileOrb = Self.makeProjectileOrbTexture()
        projectileBolt = Self.makeProjectileBoltTexture()
        projectileCrescent = Self.makeProjectileCrescentTexture()
        telegraphCircleRing = Self.makeRingTexture(diameter: 128, lineWidth: 4.0, strokeAlpha: 0.92, dashed: true)
        telegraphCircleFill = Self.makeFilledCircleTexture(diameter: 128, alpha: 0.34)
        solidPixel = Self.makeSolidWhiteTexture()
        glowRing = Self.makeRingTexture(diameter: 96, lineWidth: 5.0, strokeAlpha: 0.85, dashed: false)
        joystickBase = Self.makeJoystickBaseTexture()
        joystickKnob = Self.makeJoystickKnobTexture()
        skillButtonOuter = Self.makeRingTexture(diameter: 120, lineWidth: 4.5, strokeAlpha: 0.95, dashed: false)
        skillButtonReadyFill = Self.makeFilledCircleTexture(diameter: 112, alpha: 0.24)
        skillButtonCooldownFill = Self.makeFilledCircleTexture(diameter: 112, alpha: 0.68)
    }

    /// Vẽ sẵn toàn bộ mặt sàn đấu trường thành 1 ảnh duy nhất (1 draw call cho toàn bộ nền).
    func arenaFloorTexture(size: CGSize, oledPureDark: Bool) -> SKTexture {
        let rounded = CGSize(width: round(size.width), height: round(size.height))
        if let existing = cachedArenaFloor,
           cachedArenaSize == rounded,
           cachedArenaPureDark == oledPureDark {
            return existing
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = min(UIScreen.main.scale, 2.0) // Giới hạn 2x giúp tiết kiệm 55% băng thông GPU trên màn 3x!
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: rounded, format: format)
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            let bounds = CGRect(origin: .zero, size: rounded)

            // Nền tối OLED giúp giảm điện năng màn hình & giảm tỏa nhiệt mặt kính
            let bgColor = oledPureDark
                ? UIColor(red: 0.025, green: 0.035, blue: 0.060, alpha: 1.0)
                : UIColor(red: 0.055, green: 0.080, blue: 0.130, alpha: 1.0)
            cg.setFillColor(bgColor.cgColor)
            cg.fill(bounds)

            // Lưới chiến thuật cực mảnh giúp người chơi căn cự ly né chiêu
            let gridStep: CGFloat = 56
            cg.setStrokeColor(UIColor(red: 0.20, green: 0.32, blue: 0.50, alpha: 0.11).cgColor)
            cg.setLineWidth(1.0)

            var x: CGFloat = bounds.midX.truncatingRemainder(dividingBy: gridStep)
            while x < rounded.width {
                cg.move(to: CGPoint(x: x, y: 0))
                cg.addLine(to: CGPoint(x: x, y: rounded.height))
                x += gridStep
            }
            var y: CGFloat = bounds.midY.truncatingRemainder(dividingBy: gridStep)
            while y < rounded.height {
                cg.move(to: CGPoint(x: 0, y: y))
                cg.addLine(to: CGPoint(x: rounded.width, y: y))
                y += gridStep
            }
            cg.strokePath()

            // Khung đấu trường bo góc & vòng tâm MOBA
            let insetRect = bounds.insetBy(dx: 28, dy: 24)
            let arenaPath = UIBezierPath(roundedRect: insetRect, cornerRadius: 28)
            cg.setStrokeColor(UIColor(red: 0.25, green: 0.58, blue: 0.85, alpha: 0.26).cgColor)
            cg.setLineWidth(2.0)
            cg.addPath(arenaPath.cgPath)
            cg.strokePath()

            // Vòng tròn tâm đấu trường (dùng để tập canh khoảng cách / spacing)
            let center = CGPoint(x: bounds.midX, y: bounds.midY)
            for radius in [CGFloat(75), CGFloat(150)] {
                let circleRect = CGRect(
                    x: center.x - radius,
                    y: center.y - radius,
                    width: radius * 2,
                    height: radius * 2
                )
                cg.setStrokeColor(UIColor(red: 0.30, green: 0.65, blue: 0.90, alpha: radius == 75 ? 0.18 : 0.10).cgColor)
                cg.setLineWidth(1.25)
                cg.strokeEllipse(in: circleRect)
            }
        }

        let texture = SKTexture(image: img)
        texture.filteringMode = .linear
        texture.usesMipmaps = false
        cachedArenaFloor = texture
        cachedArenaSize = rounded
        cachedArenaPureDark = oledPureDark
        return texture
    }

    // MARK: - Private Procedural Texture Builders

    private static func makeRenderer(size: CGSize) -> UIGraphicsImageRenderer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format)
    }

    private static func makePlayerCoreTexture() -> SKTexture {
        let size = CGSize(width: 48, height: 48)
        let img = makeRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            let center = CGPoint(x: 24, y: 24)

            // Vòng sáng ngoài màu xanh ngọc
            let colors = [
                UIColor(red: 0.35, green: 0.95, blue: 1.0, alpha: 0.85).cgColor,
                UIColor(red: 0.12, green: 0.62, blue: 0.95, alpha: 0.35).cgColor,
                UIColor(red: 0.12, green: 0.62, blue: 0.95, alpha: 0.0).cgColor
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.55, 1.0]) {
                cg.drawRadialGradient(gradient, startCenter: center, startRadius: 2, endCenter: center, endRadius: 23, options: [])
            }

            // Nhân chính sắc nét
            cg.setFillColor(UIColor(red: 0.10, green: 0.86, blue: 0.96, alpha: 1.0).cgColor)
            cg.fillEllipse(in: CGRect(x: 11, y: 11, width: 26, height: 26))

            // Viền trắng mảnh
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.95).cgColor)
            cg.setLineWidth(2.2)
            cg.strokeEllipse(in: CGRect(x: 11, y: 11, width: 26, height: 26))

            // Chấm tâm nhỏ giúp canh né sát nút
            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: CGRect(x: 20.5, y: 20.5, width: 7, height: 7))
        }
        let tex = SKTexture(image: img)
        tex.usesMipmaps = false
        return tex
    }

    private static func makeInvulnerableShieldTexture() -> SKTexture {
        let size = CGSize(width: 72, height: 72)
        let img = makeRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor(red: 1.0, green: 0.85, blue: 0.28, alpha: 0.22).cgColor)
            cg.fillEllipse(in: CGRect(x: 6, y: 6, width: 60, height: 60))
            cg.setStrokeColor(UIColor(red: 1.0, green: 0.90, blue: 0.40, alpha: 0.95).cgColor)
            cg.setLineWidth(3.2)
            cg.strokeEllipse(in: CGRect(x: 6, y: 6, width: 60, height: 60))
        }
        let tex = SKTexture(image: img)
        tex.usesMipmaps = false
        return tex
    }

    private static func makeProjectileOrbTexture() -> SKTexture {
        let size = CGSize(width: 64, height: 64)
        let img = makeRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            let center = CGPoint(x: 32, y: 32)
            let colors = [
                UIColor.white.cgColor,
                UIColor.white.withAlphaComponent(0.85).cgColor,
                UIColor.white.withAlphaComponent(0.22).cgColor,
                UIColor.white.withAlphaComponent(0.0).cgColor
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.42, 0.72, 1.0]) {
                cg.drawRadialGradient(gradient, startCenter: center, startRadius: 1, endCenter: center, endRadius: 31, options: [])
            }
        }
        let tex = SKTexture(image: img)
        tex.usesMipmaps = false
        return tex
    }

    private static func makeProjectileBoltTexture() -> SKTexture {
        let size = CGSize(width: 84, height: 32)
        let img = makeRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            // Đầu nhọn hướng +X (sang phải) để khớp atan2(dy, dx) của SpriteKit
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 80, y: 16))
            path.addQuadCurve(to: CGPoint(x: 12, y: 6), controlPoint: CGPoint(x: 52, y: 2))
            path.addQuadCurve(to: CGPoint(x: 4, y: 16), controlPoint: CGPoint(x: 18, y: 16))
            path.addQuadCurve(to: CGPoint(x: 12, y: 26), controlPoint: CGPoint(x: 18, y: 16))
            path.addQuadCurve(to: CGPoint(x: 80, y: 16), controlPoint: CGPoint(x: 52, y: 30))
            path.close()

            cg.setFillColor(UIColor.white.withAlphaComponent(0.95).cgColor)
            cg.addPath(path.cgPath)
            cg.fillPath()

            // Lõi sáng bên trong
            let core = UIBezierPath(roundedRect: CGRect(x: 24, y: 12, width: 46, height: 8), cornerRadius: 4)
            cg.setFillColor(UIColor.white.cgColor)
            cg.addPath(core.cgPath)
            cg.fillPath()
        }
        let tex = SKTexture(image: img)
        tex.usesMipmaps = false
        return tex
    }

    private static func makeProjectileCrescentTexture() -> SKTexture {
        let size = CGSize(width: 56, height: 56)
        let img = makeRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 48, y: 28))
            path.addQuadCurve(to: CGPoint(x: 14, y: 6), controlPoint: CGPoint(x: 38, y: 8))
            path.addQuadCurve(to: CGPoint(x: 30, y: 28), controlPoint: CGPoint(x: 32, y: 18))
            path.addQuadCurve(to: CGPoint(x: 14, y: 50), controlPoint: CGPoint(x: 32, y: 38))
            path.addQuadCurve(to: CGPoint(x: 48, y: 28), controlPoint: CGPoint(x: 38, y: 48))
            path.close()

            cg.setFillColor(UIColor.white.cgColor)
            cg.addPath(path.cgPath)
            cg.fillPath()
        }
        let tex = SKTexture(image: img)
        tex.usesMipmaps = false
        return tex
    }

    private static func makeRingTexture(diameter: CGFloat, lineWidth: CGFloat, strokeAlpha: CGFloat, dashed: Bool) -> SKTexture {
        let size = CGSize(width: diameter, height: diameter)
        let img = makeRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            let inset = lineWidth * 0.5 + 1.5
            let rect = CGRect(x: inset, y: inset, width: diameter - inset * 2, height: diameter - inset * 2)
            cg.setStrokeColor(UIColor.white.withAlphaComponent(strokeAlpha).cgColor)
            cg.setLineWidth(lineWidth)
            if dashed {
                cg.setLineDash(phase: 0, lengths: [10, 6])
            }
            cg.strokeEllipse(in: rect)
        }
        let tex = SKTexture(image: img)
        tex.usesMipmaps = false
        return tex
    }

    private static func makeFilledCircleTexture(diameter: CGFloat, alpha: CGFloat) -> SKTexture {
        let size = CGSize(width: diameter, height: diameter)
        let img = makeRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor.white.withAlphaComponent(alpha).cgColor)
            cg.fillEllipse(in: CGRect(x: 2, y: 2, width: diameter - 4, height: diameter - 4))
        }
        let tex = SKTexture(image: img)
        tex.usesMipmaps = false
        return tex
    }

    private static func makeSolidWhiteTexture() -> SKTexture {
        let size = CGSize(width: 8, height: 8)
        let img = makeRenderer(size: size).image { ctx in
            ctx.cgContext.setFillColor(UIColor.white.cgColor)
            ctx.cgContext.fill(CGRect(origin: .zero, size: size))
        }
        let tex = SKTexture(image: img)
        tex.usesMipmaps = false
        return tex
    }

    private static func makeJoystickBaseTexture() -> SKTexture {
        let size = CGSize(width: 120, height: 120)
        let img = makeRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor.white.withAlphaComponent(0.08).cgColor)
            cg.fillEllipse(in: CGRect(x: 4, y: 4, width: 112, height: 112))
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.32).cgColor)
            cg.setLineWidth(2.5)
            cg.strokeEllipse(in: CGRect(x: 4, y: 4, width: 112, height: 112))
        }
        let tex = SKTexture(image: img)
        tex.usesMipmaps = false
        return tex
    }

    private static func makeJoystickKnobTexture() -> SKTexture {
        let size = CGSize(width: 56, height: 56)
        let img = makeRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor(red: 0.30, green: 0.86, blue: 1.0, alpha: 0.85).cgColor)
            cg.fillEllipse(in: CGRect(x: 4, y: 4, width: 48, height: 48))
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.9).cgColor)
            cg.setLineWidth(2.0)
            cg.strokeEllipse(in: CGRect(x: 4, y: 4, width: 48, height: 48))
        }
        let tex = SKTexture(image: img)
        tex.usesMipmaps = false
        return tex
    }
}
