import SpriteKit
import UIKit

/// Bộ tái sử dụng SKSpriteNode (Object Pool) giúp gần như 0 lần cấp phát/hủy node trong lúc chơi,
/// giảm đáng kể tải CPU/ARC và giữ nhiệt độ iPhone mát hơn khi luyện lâu.
final class SpritePool {
    private unowned let parent: SKNode
    private let defaultZPosition: CGFloat
    private let defaultTexture: SKTexture
    private var available: [SKSpriteNode] = []

    init(parent: SKNode, texture: SKTexture, zPosition: CGFloat, prewarmCount: Int) {
        self.parent = parent
        self.defaultTexture = texture
        self.defaultZPosition = zPosition
        self.available.reserveCapacity(prewarmCount)
        for _ in 0..<prewarmCount {
            let node = createNode()
            available.append(node)
        }
    }

    func acquire(texture: SKTexture? = nil, color: UIColor = .white, size: CGSize, alpha: CGFloat = 1.0) -> SKSpriteNode {
        let node: SKSpriteNode
        if let recycled = available.popLast() {
            node = recycled
        } else {
            node = createNode()
        }

        if let tex = texture {
            node.texture = tex
        } else {
            node.texture = defaultTexture
        }

        node.color = color
        node.colorBlendFactor = 1.0
        node.size = size
        node.alpha = alpha
        node.zRotation = 0
        node.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        node.xScale = 1.0
        node.yScale = 1.0
        node.isHidden = false
        return node
    }

    func release(_ node: SKSpriteNode?) {
        guard let node else { return }
        node.removeAllActions()
        node.isHidden = true
        node.alpha = 0
        available.append(node)
    }

    private func createNode() -> SKSpriteNode {
        let node = SKSpriteNode(texture: defaultTexture)
        node.zPosition = defaultZPosition
        node.colorBlendFactor = 1.0
        node.isHidden = true
        node.alpha = 0
        parent.addChild(node)
        return node
    }
}
