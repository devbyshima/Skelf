// What the cards do while the window changes size. They fill the row at every width, and when there's
// room for one more in it, or for one less, they move over. None of them ever crosses another: a card
// that stays in its row slides along it, and one that goes to the next row leaves where the row ends
// and comes in where the next begins, as words do in a text.
//
// Everything here only adds to where a card is and fades away, so a card can be sent somewhere else
// halfway, and the window's own size is never waited for.

import AppKit
import QuartzCore

enum Reflow {
    /// A card, or the title of a section, with the place it had and the one it has now. One that goes
    /// to another row has how many places the cards move along in the row it leaves and in the new one.
    struct Move {
        let view: NSView
        let from: NSRect, to: NSRect
        let newRow: (out: Int, in: Int)?
    }

    private static let moving = 0.36
    private static let gap: CGFloat = 14, edge: CGFloat = 18

    /// `scrolled` is how far the page was scrolled along at the same moment.
    static func run(_ moves: [Move], scrolled: CGFloat) {
        // Where each row went, and where it came from, told by the cards that stayed in it.
        var wentTo: [CGFloat: CGFloat] = [:], cameFrom: [CGFloat: CGFloat] = [:]
        for move in moves where move.newRow == nil && move.to.width > 1 {
            wentTo[move.from.minY] = move.to.minY
            cameFrom[move.to.minY] = move.from.minY
        }
        for move in moves {
            guard let layer = move.view.layer, move.to.width > 1 else { continue }
            let from = move.from.origin, to = move.to.origin, size = move.from.width / move.to.width - 1
            func away(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x - to.x, y: y - to.y + scrolled) }
            guard let row = move.newRow else { slide(layer, away(from.x, from.y), size); continue }
            // The places it would go to if its old row had room for it, and would come from if it had
            // been in the new one.
            let was = move.from.width + gap, now = move.to.width + gap
            let next = ((from.x - edge) / was).rounded() + along(row.out)
            let before = ((to.x - edge) / now).rounded() - along(row.in)
            wrap(layer, size, from: away(from.x, from.y),
                 towards: away(edge + next * now, (wentTo[from.y] ?? from.y + scrolled) - scrolled),
                 comingFrom: away(edge + before * was, cameFrom[to.y] ?? to.y - scrolled))
        }
    }

    /// Far down the page a whole row goes to another one, and nothing is left in it to keep up with.
    private static func along(_ places: Int) -> CGFloat { CGFloat(min(max(places, -3), 3)) }

    private static func slide(_ layer: CALayer, _ away: CGPoint, _ size: CGFloat) {
        let from: [String: (Any, Any)] = ["position": (NSValue(point: away), NSValue(point: .zero)),
                                          "transform.scale.xy": (size, 0)]
        for (path, (start, end)) in from {
            let spring = CASpringAnimation(perceptualDuration: moving, bounce: 0)
            spring.keyPath = path
            spring.fromValue = start
            spring.toValue = end
            spring.isAdditive = true
            spring.duration = spring.settlingDuration
            // With a name of its own it adds to the ones that are under way. Without any, a card just
            // outside the window would lose it.
            count += 1
            layer.add(spring, forKey: "slide\(count)")
        }
    }
    private static var count = 0

    /// The card moves along with its old row until it has faded, and from then on with its new one.
    private static func wrap(_ layer: CALayer, _ size: CGFloat, from: CGPoint, towards: CGPoint, comingFrom start: CGPoint) {
        let leaving = 0.11, appearing = 0.16, all = 0.64, steps = 96, speed = 2 * .pi / moving
        let own = CGFloat(layer.opacity)                     // less for a skill that's off
        let light = CGFloat(layer.presentation()?.opacity ?? layer.opacity)     // it may be on its way already
        var places: [NSValue] = [], sizes: [CGFloat] = [], lights: [CGFloat] = []
        for step in 0...steps {
            let time = all * Double(step) / Double(steps)
            let left = step == steps ? 0 : (1 + speed * time) * exp(-speed * time)    // as the cards that slide
            sizes.append(size * left)
            if time < leaving {
                places.append(NSValue(point: CGPoint(x: towards.x + (from.x - towards.x) * left, y: towards.y + (from.y - towards.y) * left)))
                lights.append(light * (1 - time / leaving))
            } else {
                places.append(NSValue(point: CGPoint(x: start.x * left, y: start.y * left)))
                lights.append(own * min(1, (time - leaving) / appearing))
            }
        }
        let together = CAAnimationGroup()
        together.animations = (["position": places, "transform.scale.xy": sizes, "opacity": lights] as [String: [Any]]).map { path, values in
            let frames = CAKeyframeAnimation(keyPath: path)
            frames.values = values
            frames.duration = all
            frames.isAdditive = path != "opacity"
            return frames
        }
        together.duration = all
        layer.add(together, forKey: "wrap")
    }
}

/// Gives cards their real size again, a few with each picture on the screen.
///
/// A card that changes size has its glass, its words and its button placed anew, and a window full of
/// them takes longer than there is between two pictures. So a card whose place changes is only scaled
/// to it, which costs nothing, and comes here to be placed when its turn is there. While the window's
/// edge moves that's only for a card that would be scaled so far that it shows.
@MainActor final class CardSizer {
    static let shared = CardSizer()
    var isHeld = false { didSet { if !isHeld { run() } } }
    private var waiting: [ObjectIdentifier: CardRootView] = [:]
    private var isRunning = false
    private var lastChange = 0.0

    func add(_ card: CardRootView) {
        waiting[ObjectIdentifier(card)] = card
        lastChange = CACurrentMediaTime()
        run()
    }
    func remove(_ card: CardRootView) { waiting[ObjectIdentifier(card)] = nil }

    private func run() {
        guard !isRunning, !waiting.isEmpty else { return }
        isRunning = true
        next()
    }
    private func next() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 60) { [self] in
            waiting = waiting.filter { $0.value.window != nil && $0.value.stretch != 1 }
            let isMoving = isHeld && CACurrentMediaTime() - lastChange < 0.12
            let off = waiting.values.filter { !isMoving || abs($0.stretch - 1) > 0.035 }
                .sorted { abs($0.stretch - 1) > abs($1.stretch - 1) }
            off.prefix(isMoving ? 2 : 4).forEach { $0.settle() }
            if waiting.isEmpty { isRunning = false } else { next() }
        }
    }
}
