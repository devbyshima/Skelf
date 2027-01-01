// How the grid comes up after the onboarding. The cards settle onto a page lying in the onboarding's
// isometric world, and the page turns to face the window. It turns as one, so the cards never cross
// each other on the way, and every step of it is a real turn, not a blend between two shapes.

import AppKit
import QuartzCore

enum Arrival {
    private static let settling = 0.36, turnsAt = 0.22, turning = 0.82

    /// Lets the cards on `page` arrive. `seen` is the part of the page that's in the window, and the
    /// frames are in the page's own measure. What's animated is only how it looks: everything is in
    /// its place from the start, and can be clicked.
    static func run(_ cards: [NSView], on page: CALayer, seen: CGRect) {
        guard !cards.isEmpty else { return }
        let all = cards.reduce(CGRect.null) { $0.union($1.frame) }
        let middle = CGPoint(x: all.midX, y: all.midY)

        let turn = CAKeyframeAnimation(keyPath: "transform")
        let lying = min(0.94 * seen.width / (0.866 * (all.width + all.height)), 0.8 * seen.height / (0.5 * (all.width + all.height)), 0.72)
        turn.values = (0...90).map { step in
            let still = 1 - eased(Double(step) / 90)
            return pose(still, size: lying, around: middle, in: seen, of: page)
        }
        turn.calculationMode = .linear
        turn.duration = turning
        turn.beginTime = page.convertTime(CACurrentMediaTime(), from: nil) + turnsAt
        turn.fillMode = .backwards
        CATransaction.begin()
        let words = cards.filter { !seen.contains($0.frame) }.flatMap(writtenOut)
        CATransaction.setCompletionBlock { words.forEach { $0.removeFromSuperlayer() } }
        cards.compactMap(\.layer).forEach(smoothEdges)
        page.add(turn, forKey: "arrival")
        CATransaction.commit()

        for card in cards {
            guard let layer = card.layer else { continue }
            // From the back corner to the front one.
            let wave = Double((card.frame.minX - all.minX) / max(all.width, 1) + (card.frame.minY - all.minY) / max(all.height, 1)) / 2
            let start = layer.convertTime(CACurrentMediaTime(), from: nil) + wave * 0.18
            let rise = CABasicAnimation(keyPath: "transform")
            // Up, in that world, is away from the page's near corner.
            rise.fromValue = CATransform3DTranslate(centerScale(layer, 0.96), 26, 26, 0)
            rise.toValue = CATransform3DIdentity
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = layer.opacity
            for part in [rise, fade] {
                part.duration = settling
                part.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
                part.beginTime = start
                part.fillMode = .backwards
                layer.add(part, forKey: "arrival-" + (part.keyPath ?? ""))
            }
        }
    }

    /// A slanted edge is drawn in steps unless it's told not to be.
    private static func smoothEdges(of layer: CALayer) {
        layer.allowsEdgeAntialiasing = true
        layer.sublayers?.forEach(smoothEdges)
    }

    /// Lying down, the page shows more of its last row than the window does, and AppKit draws words
    /// only where it expects them to be seen. Pictures of them stand in until the page is up.
    private static func writtenOut(in view: NSView) -> [CALayer] {
        guard view is NSTextField || view is NSButton else { return view.subviews.flatMap(writtenOut) }
        guard !view.isHidden, let layer = view.layer, let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return [] }
        view.cacheDisplay(in: view.bounds, to: picture)
        let words = CALayer()
        words.frame = layer.bounds
        words.contents = picture.cgImage
        layer.addSublayer(words)
        return [words]
    }

    /// Gathers speed gently, is quickest a third of the way, and comes to rest softly. One curve, so
    /// nowhere does the speed jump.
    private static func eased(_ time: Double) -> Double { 1 - pow(1 - time * time, 3.6) }

    /// The page turned `still` of the way back to lying flat: a quarter turn's half about its own
    /// middle, and tipped until all three axes look equally long.
    private static func pose(_ still: Double, size: CGFloat, around middle: CGPoint, in seen: CGRect, of page: CALayer) -> CATransform3D {
        let spin = still * .pi / 4, tip = CGFloat(cos(still * 0.9553166))
        let scale = pow(size * 1.2247, still)                // in even steps to the eye
        var turned = CATransform3DIdentity
        turned.m11 = scale * cos(spin)
        turned.m12 = scale * sin(spin) * tip
        turned.m21 = -scale * sin(spin)
        turned.m22 = scale * cos(spin) * tip
        // The middle of the cards goes to the middle of the window.
        turned.m41 = (seen.midX - middle.x) * still
        turned.m42 = (seen.midY - middle.y) * still
        let anchor = CGPoint(x: page.bounds.minX + page.anchorPoint.x * page.bounds.width, y: page.bounds.minY + page.anchorPoint.y * page.bounds.height)
        let x = middle.x - anchor.x, y = middle.y - anchor.y
        return CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-x, -y, 0), turned), CATransform3DMakeTranslation(x, y, 0))
    }
}
