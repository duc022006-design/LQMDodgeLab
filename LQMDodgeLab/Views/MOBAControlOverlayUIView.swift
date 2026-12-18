import UIKit
import SceneKit
import simd

/// Lớp phủ điều khiển đa chạm chuẩn MOBA Liên Quân Mobile viết thuần UIKit/CALayer:
/// - Độ trễ < 1 khung hình, hỗ trợ vừa miết Joystick ngón cái trái vừa kéo ngắm Tốc Biến / Lướt ngón cái phải.
/// - Không kích hoạt SwiftUI re-render; đồng hồ hồi chiêu chỉ cập nhật ở 15Hz và tự tắt hoàn toàn khi tạm dừng.
final class MOBAControlOverlayUIView: UIView {
    weak var controller: DodgeArena3DController?
    weak var hudState: ArenaHUDState?

    var joystickStyle: JoystickStyle = .floating {
        didSet { updateJoystickAppearance(active: joystickTouch != nil) }
    }

    var isOverlayPaused: Bool = false {
        didSet {
            displayLink?.isPaused = isOverlayPaused
            if isOverlayPaused {
                cancelAllTouches()
            }
        }
    }

    // MARK: - Joystick State & Layers
    private let joyBaseLayer = CAShapeLayer()
    private let joyKnobLayer = CAShapeLayer()
    private var joystickTouch: UITouch?
    private var joystickOrigin = CGPoint(x: 112, y: 280)
    private var joystickKnobOffset = CGPoint.zero
    private let joystickRadius: CGFloat = 54.0

    // MARK: - Skill Buttons
    private enum ButtonKind {
        case dash
        case flicker
        case shield
    }

    private final class SkillButtonSlot {
        let kind: ButtonKind
        var center: CGPoint = .zero
        let radius: CGFloat
        let accent: UIColor
        let bgLayer = CAShapeLayer()
        let ringLayer = CAShapeLayer()
        let cdOverlayLayer = CAShapeLayer()
        let titleLabel = UILabel()
        let cdLabel = UILabel()
        var lastDisplayedText: String = ""

        init(kind: ButtonKind, radius: CGFloat, title: String, symbol: String, accent: UIColor) {
            self.kind = kind
            self.radius = radius
            self.accent = accent

            bgLayer.fillColor = UIColor(red: 0.05, green: 0.08, blue: 0.14, alpha: 0.78).cgColor
            ringLayer.fillColor = UIColor.clear.cgColor
            ringLayer.strokeColor = accent.cgColor
            ringLayer.lineWidth = 3.2

            cdOverlayLayer.fillColor = UIColor(white: 0.0, alpha: 0.68).cgColor
            cdOverlayLayer.isHidden = true

            titleLabel.text = "\(symbol)\n\(title)"
            titleLabel.numberOfLines = 2
            titleLabel.textAlignment = .center
            titleLabel.font = UIFont.systemFont(ofSize: radius >= 34 ? 11.0 : 10.0, weight: .heavy)
            titleLabel.textColor = .white

            cdLabel.textAlignment = .center
            cdLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 16, weight: .black)
            cdLabel.textColor = .white
            cdLabel.isHidden = true
        }
    }

    private var buttons: [SkillButtonSlot] = []
    private var skillTouch: UITouch?
    private var activeSkillKind: ButtonKind?
    private var aimedDirection = SIMD2<Float>(0, 1)
    private var displayLink: CADisplayLink?

    // MARK: - Init

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        setupLayers()
        startCooldownDisplayLink()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        displayLink?.invalidate()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            displayLink?.invalidate()
            displayLink = nil
        } else if displayLink == nil {
            startCooldownDisplayLink()
        }
    }

    private func startCooldownDisplayLink() {
        let link = CADisplayLink(target: self, selector: #selector(refreshCooldownLabels))
        if #available(iOS 15.0, *) {
            // Chỉ cần 15Hz cho chữ số hồi chiêu -> cực nhẹ CPU/GPU!
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 15, preferred: 15)
        } else {
            link.preferredFramesPerSecond = 15
        }
        link.add(to: .main, forMode: .common)
        link.isPaused = isOverlayPaused
        displayLink = link
    }

    // MARK: - Visual Setup & Layout

    private func setupLayers() {
        // Joystick
        let d = joystickRadius * 2
        joyBaseLayer.path = UIBezierPath(ovalIn: CGRect(x: -joystickRadius, y: -joystickRadius, width: d, height: d)).cgPath
        joyBaseLayer.fillColor = UIColor(white: 1.0, alpha: 0.08).cgColor
        joyBaseLayer.strokeColor = UIColor(red: 0.30, green: 0.88, blue: 1.0, alpha: 0.45).cgColor
        joyBaseLayer.lineWidth = 2.4
        layer.addSublayer(joyBaseLayer)

        let kd: CGFloat = 46
        joyKnobLayer.path = UIBezierPath(ovalIn: CGRect(x: -kd * 0.5, y: -kd * 0.5, width: kd, height: kd)).cgPath
        joyKnobLayer.fillColor = UIColor(red: 0.24, green: 0.88, blue: 1.0, alpha: 0.88).cgColor
        joyKnobLayer.strokeColor = UIColor.white.cgColor
        joyKnobLayer.lineWidth = 2.0
        layer.addSublayer(joyKnobLayer)

        // 3 Nút kỹ năng MOBA góc phải dưới (Lướt to nhất ở góc, Tốc Biến & Băng Sương xếp cánh cung)
        let dashBtn = SkillButtonSlot(
            kind: .dash,
            radius: 36,
            title: "LƯỚT",
            symbol: "⚡",
            accent: UIColor(red: 0.22, green: 0.88, blue: 1.0, alpha: 1.0)
        )
        let flickerBtn = SkillButtonSlot(
            kind: .flicker,
            radius: 31,
            title: "T.BIẾN",
            symbol: "✦",
            accent: UIColor(red: 1.0, green: 0.82, blue: 0.24, alpha: 1.0)
        )
        let shieldBtn = SkillButtonSlot(
            kind: .shield,
            radius: 29,
            title: "B.SƯƠNG",
            symbol: "🛡",
            accent: UIColor(red: 0.78, green: 0.54, blue: 1.0, alpha: 1.0)
        )

        buttons = [dashBtn, flickerBtn, shieldBtn]
        for b in buttons {
            let bd = b.radius * 2
            let circlePath = UIBezierPath(ovalIn: CGRect(x: -b.radius, y: -b.radius, width: bd, height: bd)).cgPath
            b.bgLayer.path = circlePath
            b.ringLayer.path = circlePath
            b.cdOverlayLayer.path = circlePath

            layer.addSublayer(b.bgLayer)
            layer.addSublayer(b.cdOverlayLayer)
            layer.addSublayer(b.ringLayer)
            addSubview(b.titleLabel)
            addSubview(b.cdLabel)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 100, bounds.height > 100 else { return }

        let safe = safeAreaInsets
        let leftBaseX = max(92, safe.left + 68)
        let bottomBaseY = bounds.height - max(86, safe.bottom + 66)
        if joystickTouch == nil {
            joystickOrigin = CGPoint(x: leftBaseX, y: bottomBaseY)
        }
        updateJoystickAppearance(active: joystickTouch != nil)

        let rightEdge = bounds.width - max(66, safe.right + 52)
        let bottomEdge = bounds.height - max(64, safe.bottom + 48)

        let centers: [ButtonKind: CGPoint] = [
            .dash:    CGPoint(x: rightEdge - 8,  y: bottomEdge - 10),
            .flicker: CGPoint(x: rightEdge - 78, y: bottomEdge - 66),
            .shield:  CGPoint(x: rightEdge - 96, y: bottomEdge + 8)
        ]

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for b in buttons {
            let c = centers[b.kind] ?? .zero
            b.center = c
            b.bgLayer.position = c
            b.ringLayer.position = c
            b.cdOverlayLayer.position = c
            let rect = CGRect(x: c.x - b.radius, y: c.y - b.radius, width: b.radius * 2, height: b.radius * 2)
            b.titleLabel.frame = rect
            b.cdLabel.frame = rect
        }
        CATransaction.commit()
    }

    // MARK: - Cooldown UI Refresh (15Hz)

    @objc private func refreshCooldownLabels() {
        guard let hud = hudState else { return }

        for b in buttons {
            let cd: Float
            switch b.kind {
            case .dash: cd = hud.liveDashCooldown
            case .flicker: cd = hud.liveFlickerCooldown
            case .shield: cd = hud.liveShieldCooldown
            }

            if cd > 0.05 {
                let txt = cd >= 1.0 ? String(format: "%.0f", ceil(cd)) : String(format: "%.1f", cd)
                if b.lastDisplayedText != txt {
                    b.lastDisplayedText = txt
                    b.cdLabel.text = txt
                }
                if b.cdLabel.isHidden {
                    b.cdLabel.isHidden = false
                    b.cdOverlayLayer.isHidden = false
                    b.titleLabel.alpha = 0.24
                    b.ringLayer.opacity = 0.35
                }
            } else if !b.lastDisplayedText.isEmpty || !b.cdLabel.isHidden {
                b.lastDisplayedText = ""
                b.cdLabel.text = ""
                b.cdLabel.isHidden = true
                b.cdOverlayLayer.isHidden = true
                b.titleLabel.alpha = 1.0
                b.ringLayer.opacity = 1.0
            }
        }
    }

    // MARK: - Multi-Touch Handling

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isOverlayPaused else { return }

        for touch in touches {
            let p = touch.location(in: self)

            // 1. Kiểm tra chạm nút kỹ năng góc phải trước
            if skillTouch == nil, let hit = buttons.first(where: { hypot(p.x - $0.center.x, p.y - $0.center.y) <= $0.radius + 14 }) {
                if hit.kind == .shield {
                    controller?.enqueueSkill(.shield)
                } else {
                    skillTouch = touch
                    activeSkillKind = hit.kind
                    aimedDirection = .zero // .zero = dùng hướng mặt tướng hiện tại nếu chỉ chạm nhanh
                    let previewKind: AimPreviewKind = (hit.kind == .flicker) ? .flicker : .dash
                    controller?.setAimPreview(kind: previewKind, direction: .zero)
                }
                continue
            }

            // 2. Nửa trái màn hình điều khiển Joystick di chuyển 3D
            if joystickTouch == nil && p.x < bounds.width * 0.55 {
                joystickTouch = touch
                if joystickStyle == .floating {
                    joystickOrigin = CGPoint(
                        x: max(68, min(bounds.width * 0.44, p.x)),
                        y: max(84, min(bounds.height - 68, p.y))
                    )
                    joystickKnobOffset = .zero
                    controller?.setJoystickVector(.zero)
                } else {
                    updateJoystickFromTouch(p)
                }
                updateJoystickAppearance(active: true)
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isOverlayPaused else { return }

        for touch in touches {
            let p = touch.location(in: self)
            if touch === joystickTouch {
                updateJoystickFromTouch(p)
            } else if touch === skillTouch,
                      let kind = activeSkillKind,
                      let slot = buttons.first(where: { $0.kind == kind }) {
                let dx = Float(p.x - slot.center.x)
                let dy = Float(p.y - slot.center.y)
                if (dx * dx + dy * dy) > 120 {
                    // Trong UIKit: +X là sang phải (+X 3D), +Y là xuống dưới màn hình (+Z 3D) -> khớp 1:1!
                    aimedDirection = CollisionMath.normalize(SIMD2<Float>(dx, dy))
                } else {
                    aimedDirection = .zero
                }
                let previewKind: AimPreviewKind = (kind == .flicker) ? .flicker : .dash
                controller?.setAimPreview(kind: previewKind, direction: aimedDirection)
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouches(touches, cancelled: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouches(touches, cancelled: true)
    }

    private func finishTouches(_ touches: Set<UITouch>, cancelled: Bool) {
        for touch in touches {
            if touch === joystickTouch {
                joystickTouch = nil
                joystickKnobOffset = .zero
                controller?.setJoystickVector(.zero)
                updateJoystickAppearance(active: false)
            } else if touch === skillTouch {
                let kind = activeSkillKind
                let dir = aimedDirection
                skillTouch = nil
                activeSkillKind = nil
                controller?.setAimPreview(kind: nil, direction: .zero)

                if !cancelled, !isOverlayPaused, let kind {
                    switch kind {
                    case .dash: controller?.enqueueSkill(.dash(dir))
                    case .flicker: controller?.enqueueSkill(.flicker(dir))
                    case .shield: controller?.enqueueSkill(.shield)
                    }
                }
            }
        }
    }

    private func cancelAllTouches() {
        joystickTouch = nil
        joystickKnobOffset = .zero
        skillTouch = nil
        activeSkillKind = nil
        controller?.setJoystickVector(.zero)
        controller?.setAimPreview(kind: nil, direction: .zero)
        updateJoystickAppearance(active: false)
    }

    private func updateJoystickFromTouch(_ p: CGPoint) {
        let dx = p.x - joystickOrigin.x
        let dy = p.y - joystickOrigin.y
        let dist = hypot(dx, dy)
        if dist < 5 {
            joystickKnobOffset = .zero
            controller?.setJoystickVector(.zero)
        } else {
            let clamped = min(dist, joystickRadius)
            let nx = dx / dist
            let ny = dy / dist
            joystickKnobOffset = CGPoint(x: nx * clamped, y: ny * clamped)
            let mag = Float(clamped / joystickRadius)
            controller?.setJoystickVector(SIMD2<Float>(Float(nx) * mag, Float(ny) * mag))
        }
        updateJoystickAppearance(active: true)
    }

    private func updateJoystickAppearance(active: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        joyBaseLayer.position = joystickOrigin
        joyKnobLayer.position = CGPoint(
            x: joystickOrigin.x + joystickKnobOffset.x,
            y: joystickOrigin.y + joystickKnobOffset.y
        )
        let alpha: Float = active ? 0.96 : (joystickStyle == .fixed ? 0.52 : 0.28)
        joyBaseLayer.opacity = alpha
        joyKnobLayer.opacity = alpha
        CATransaction.commit()
    }
}
