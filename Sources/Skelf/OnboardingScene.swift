// The isometric world of the onboarding: a MacBook whose cards float off its screen, a block for
// every skill, a card on its way into Claude, the three keys that open the menu, and a switch for
// every setting.
//
// It's built of SceneKit solids seen by a camera without perspective, and it's one world: between
// two steps things travel to where the next step needs them. Everything that moves is a `Mover`, a
// node on springs, so a step can be left while the last one is still arriving.

import AppKit
import SceneKit

/// One step of the onboarding.
enum OnboardingStep: Int, CaseIterable {
    case welcome, found, copy, menu, settings
}

@MainActor
final class OnboardingWorld {
    let scene = SCNScene()
    let camera = SCNNode()
    private(set) var step: OnboardingStep?

    private var bodies: [Mover] = []
    /// Where the camera looks: how far right of the world's middle and above it, and as its size
    /// half the height it sees.
    private let eye = Mover(SCNNode())
    private var cards: [Card] = []
    private let laptop: Laptop
    private let prompt: Prompt
    private let keys: [Mover]
    private let menu: Menu
    private let switches: [Switch]
    /// The copy on its way from the card into the prompt.
    private let flyer: Card?
    private let look: Look
    private var clock = 0.0
    private var typed = 0
    private enum Flight { case waiting, off }
    private var flying = Flight.waiting

    /// What's drawn on a card: a skill's name and its picture, and what Claude knows it by.
    struct Face { let name: String; let command: String; let picture: CGImage }

    /// The view, and the part of it that what a step shows is to fill.
    private var view = CGSize(width: 1200, height: 716)
    private var box = CGRect(x: 0, y: 0, width: 1200, height: 716)

    /// As many cards as fill a whole field of blocks.
    static func count(of skills: Int) -> Int { [24, 20, 15, 12, 9, 6, 4, 3, 2].first { $0 <= skills } ?? 1 }

    init(faces: [Face], switches icons: [(Icon, Bool)], dark: Bool) {
        let look = Look(dark: dark)
        self.look = look
        cards = faces.enumerated().map { Card($1, index: $0, look: look) }
        laptop = Laptop(faces: Array(faces.prefix(10)), look: look)
        prompt = Prompt(command: faces.first?.command ?? "/write", look: look)
        keys = ["⌥", "⌘", "S"].map { Mover(Solid.key($0, look: look)) }
        menu = Menu(faces: Array(faces.prefix(5)), look: look)
        switches = icons.map { Switch($0.0, isOn: $0.1, look: look) }
        flyer = faces.first.map { Card($0, index: 0, look: look) }

        bodies = [eye, laptop.body, laptop.lid, prompt.body, menu.body] + keys + cards.flatMap { [$0.body, $0.block] }
        bodies += switches.flatMap { [$0.body, $0.knob] } + [flyer?.body].compactMap { $0 }
        for body in bodies where body.node.parent == nil && body !== eye { scene.rootNode.addChildNode(body.node) }
        light()
    }

    // MARK: Light and camera

    private func light() {
        func sun(_ from: SCNVector3, _ strength: CGFloat) -> SCNLight {
            let light = SCNLight()
            light.type = .directional
            light.intensity = strength
            let node = SCNNode()
            node.light = light
            node.position = from
            node.look(at: SCNVector3Zero)
            scene.rootNode.addChildNode(node)
            return light
        }
        // A top face gets 1 in all, so a picture lying on one keeps its own colors.
        let key = sun(SCNVector3(-7, 20, 6), 500)
        key.castsShadow = true
        key.shadowMode = .forward
        key.shadowMapSize = CGSize(width: 2048, height: 2048)
        key.shadowSampleCount = 48
        key.shadowRadius = 22
        key.shadowColor = NSColor(white: 0, alpha: look.dark ? 0.55 : 0.2)
        key.orthographicScale = 11
        key.zNear = 1
        key.zFar = 60
        key.automaticallyAdjustsShadowProjection = false
        _ = sun(SCNVector3(4, 2, 20), 240)
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 530
        let sky = SCNNode()
        sky.light = ambient
        scene.rootNode.addChildNode(sky)

        let ground = SCNPlane(width: 80, height: 80)
        ground.firstMaterial?.lightingModel = .shadowOnly
        let floor = SCNNode(geometry: ground)
        floor.eulerAngles.x = -.pi / 2
        floor.position.y = -0.01
        scene.rootNode.addChildNode(floor)

        let lens = SCNCamera()
        lens.usesOrthographicProjection = true
        lens.zNear = 1
        lens.zFar = 120
        camera.camera = lens
        camera.eulerAngles = SCNVector3(-0.6154797, CGFloat.pi / 4, 0)   // atan(1/√2): all three axes equally long
        scene.rootNode.addChildNode(camera)
    }

    private static let right = SCNVector3(0.70711, 0, -0.70711), up = SCNVector3(-0.40825, 0.8165, -0.40825)

    private func aim() {
        let at = eye.node.position, back = CGFloat(50) / 3.0.squareRoot()
        camera.position = SCNVector3(at.x * Self.right.x + at.y * Self.up.x + back, at.y * Self.up.y + back,
                                     at.x * Self.right.z + at.y * Self.up.z + back)
        camera.camera?.orthographicScale = Double(eye.node.scale.x)
    }

    /// The view has another size, or the part of it that's free for the picture has.
    func fill(_ box: CGRect, of view: CGSize) {
        guard view.width > 0, view.height > 0, box.width > 0, box.height > 0, box != self.box || view != self.view else { return }
        let resized = view != self.view
        (self.view, self.box) = (view, box)
        guard let step else { return }
        look(at: step)
        if resized { eye.settle(); aim() }
    }

    /// Moves the camera so that what the step shows fills the box.
    private func look(at step: OnboardingStep) {
        let shown: [Mover]
        switch step {
        case .welcome: shown = [laptop.body] + cards.prefix(10).map(\.body)
        case .found: shown = cards.flatMap { [$0.body, $0.block] }
        case .copy: shown = [prompt.body] + cards.prefix(1).map(\.body)
        case .menu: shown = keys + [menu.body]
        case .settings: shown = switches.map(\.body)
        }
        let points = shown.flatMap(\.corners)
        let across = points.map { $0.x * Self.right.x + $0.z * Self.right.z }
        let above = points.map { $0.x * Self.up.x + $0.y * Self.up.y + $0.z * Self.up.z }
        guard let left = across.min(), let right = across.max(), let foot = above.min(), let top = above.max() else { return }
        // One unit is never more than 130 points, so a single skill doesn't fill the window.
        let unit = max((right - left) / box.width, (top - foot) / box.height, 1 / 130)
        eye.to(delay: 0) {
            $0.at = SCNVector3((left + right) / 2 - (self.box.midX - self.view.width / 2) * unit,
                               (top + foot) / 2 + (self.box.midY - self.view.height / 2) * unit, 0)
            $0.size = unit * self.view.height / 2
        }
    }

    // MARK: Time

    /// Moves everything on by `time`. False once all of it stands still.
    func advance(_ time: Double) -> Bool {
        clock += time
        var moving = false
        // Small even steps: a spring that is handed a long frame would leap.
        let parts = max(1, Int((min(time, 0.1) / 0.004).rounded(.up)))
        for body in bodies {
            for _ in 0..<parts { body.advance(min(time, 0.1) / Double(parts)) }
            body.apply()
            moving = moving || body.isMoving
        }
        aim()
        if step == .copy {
            if let flyer, flying == .waiting, clock > 0.55 { flying = .off; self.fly(flyer) }
            let letters = min(max(Int((clock - 1.15) / 0.07), 0), prompt.command.count)
            if letters != typed { typed = letters; moving = prompt.type(letters) || moving }
            moving = moving || letters < prompt.command.count
        }
        return moving
    }

    /// Puts everything where it's going at once, for whoever asked for less motion.
    func settle() {
        for body in bodies { body.settle() }
        flying = .off
        clock = 1.15 + Double(prompt.command.count) * 0.07 + 1
        typed = prompt.command.count
        prompt.type(typed)
        aim()
    }

    /// A card's picture has arrived.
    func show(_ picture: CGImage, on index: Int) {
        guard cards.indices.contains(index) else { return }
        cards[index].show(picture)
    }

    // MARK: The steps

    func go(to next: OnboardingStep) {
        let first = step == nil
        step = next
        clock = 0
        typed = 0
        if next == .copy { prompt.type(0) }
        place(next)
        look(at: next)
        if first { enter() }
    }

    /// A setting was switched: its switch here goes along.
    func turn(_ index: Int, on: Bool) {
        guard switches.indices.contains(index) else { return }
        switches[index].turn(on: on)
    }
    /// A key goes down, and comes back up.
    func press(_ index: Int, down: Bool) {
        guard step == .menu, keys.indices.contains(index) else { return }
        keys[index].to(delay: 0) { $0.at = Self.key(index); $0.stretch.y = down ? 0.62 : 1 }
    }
    private static func key(_ index: Int) -> SCNVector3 { SCNVector3(CGFloat(index - 1) * 1.62, 0, 1.55) }

    /// Where it all begins: the lid closed, the cards still on the screen.
    private func enter() {
        for body in bodies { body.settle() }
        laptop.lid.set { $0.turn.x = .pi / 2 - 0.02 }
        for (i, card) in cards.prefix(10).enumerated() {
            card.body.set { $0.at = Laptop.place(i, out: 0.03); $0.seen = 0 }
            card.body.delay = 0.55 + Double(i) * 0.04
        }
        eye.set { $0.size *= 0.9 }
    }

    private func place(_ step: OnboardingStep) {
        laptop.body.to(delay: 0) {
            $0.at.y = step == .welcome ? 0 : -3.4
            $0.size = step == .welcome ? 1 : 0.7
            $0.seen = step == .welcome ? 1 : 0
        }
        laptop.lid.to(delay: 0) { $0.at = Laptop.hinge; $0.turn.x = -Laptop.lean }
        placeCards(step)
        prompt.body.to(delay: step == .copy ? 0.12 : 0) {
            $0.at = step == .copy ? SCNVector3(1.5, 0, 0) : SCNVector3(4, -2, 0)
            $0.size = step == .copy ? 1 : 0.6
            $0.seen = step == .copy ? 1 : 0
        }
        for (i, key) in keys.enumerated() {
            key.to(delay: step == .menu ? 0.06 + Double(i) * 0.09 : 0) {
                $0.at = Self.key(i)
                if step != .menu { $0.at.y = -2.4; $0.size = 0.5; $0.seen = 0 }
            }
        }
        menu.body.to(delay: step == .menu ? 0.32 : 0) {
            $0.at = SCNVector3(0, step == .menu ? 0.3 : 0, -1.1)
            if step != .menu { $0.size = 0.3; $0.seen = 0 }
        }
        for (i, item) in switches.enumerated() {
            item.body.to(delay: step == .settings ? 0.06 + Double(i) * 0.08 : 0) {
                $0.at = SCNVector3(0, 0, (CGFloat(i) - CGFloat(switches.count - 1) / 2) * 1.95)
                if step != .settings { $0.at.y = -2.4; $0.size = 0.5; $0.seen = 0 }
            }
        }
        flying = .waiting
        flyer?.body.to(delay: 0) { Self.copied(&$0); $0.seen = 0 }
        flyer?.body.settle()
    }

    /// The card that's copied stands beside the prompt.
    private static func copied(_ pose: inout Mover.Pose) {
        pose.at = SCNVector3(-2.1, 1.5, 0.1)
        pose.turn.x = .pi / 2 - 0.16
        pose.size = 2
    }
    private func fly(_ flyer: Card) {
        flyer.body.set { Self.copied(&$0); $0.at.z += 0.08; $0.seen = 1 }
        flyer.body.to(delay: 0) { $0.at = SCNVector3(0.55, 0.5, -0.1); $0.size = 0.35; $0.seen = 0 }
    }

    private func placeCards(_ step: OnboardingStep) {
        for (i, card) in cards.enumerated() {
            let spot = Self.field(i, of: cards.count)
            card.block.to(delay: step == .found ? 0.1 + spot.wave : 0) {
                $0.at = SCNVector3(spot.at.x, spot.height / 2 - (step == .found ? 0 : 0.5), spot.at.y)
                $0.stretch = SCNVector3(1, spot.height, 1)
                $0.seen = step == .found ? 1 : 0
            }
            card.body.to(delay: 0) {
                $0.at = SCNVector3(spot.at.x, -1.8, spot.at.y)   // out of sight, under its place
                $0.size = 0.5
                $0.seen = 0
            }
            switch step {
            case .welcome where i < 10:
                card.body.to(delay: 0.03 * Double(i)) {
                    $0.at = Laptop.place(i, out: 3 - CGFloat(i % 5) * 0.62 + CGFloat(i / 5) * 0.35)   // a sweep, so none hides another
                    $0.turn.x = .pi / 2 - Laptop.lean
                }
            case .found:
                card.body.to(delay: 0.1 + spot.wave) { $0.at = SCNVector3(spot.at.x, spot.height + 0.03, spot.at.y) }
            case .copy where i == 0:
                card.body.to(delay: 0) { Self.copied(&$0) }
            default: break
            }
        }
    }

    /// A skill's place in the field of blocks, with its height and how long the wave that raises
    /// them takes to reach it.
    private static func field(_ index: Int, of count: Int) -> (at: CGPoint, height: CGFloat, wave: Double) {
        let columns = [24: 6, 20: 5, 15: 5, 12: 4, 9: 3, 6: 3, 4: 2][count] ?? count
        let rows = (count + columns - 1) / columns
        let column = index % columns, row = index / columns
        let uneven = CGFloat((column * 7 + row * 11 + 3) % 5) / 4
        return (CGPoint(x: (CGFloat(column) - CGFloat(columns - 1) / 2) * 1.16, y: (CGFloat(row) - CGFloat(rows - 1) / 2) * 1.5),
                // Lower to the front, or the front ones would hide the others.
                0.3 + uneven * 0.5 + CGFloat(rows - 1 - row) * 0.3 + CGFloat(columns - 1 - column) * 0.16, Double(column + row) * 0.06)
    }
}

// MARK: - Springs

/// A node and where it's going. It gets there on a spring, and takes its speed along when it's sent
/// elsewhere on the way.
@MainActor
final class Mover {
    struct Pose {
        var at = SCNVector3Zero
        var turn = SCNVector3Zero
        var size: CGFloat = 1
        var stretch = SCNVector3(1, 1, 1)
        var seen: CGFloat = 1

        var numbers: [Double] {
            [at.x, at.y, at.z, turn.x, turn.y, turn.z, size, stretch.x, stretch.y, stretch.z, seen].map(Double.init)
        }
    }

    let node: SCNNode
    var delay = 0.0
    private var goal = Pose()
    private var hasShadow = true
    private lazy var casting: [SCNNode] = node.childNodes { part, _ in part.geometry != nil && part.castsShadow }
    private var now = Pose().numbers
    private var speed = [Double](repeating: 0, count: 11)

    init(_ node: SCNNode) { self.node = node }

    func to(delay: Double, _ change: (inout Pose) -> Void) {
        var pose = Pose()
        change(&pose)
        goal = pose
        self.delay = delay
    }
    /// Starts from somewhere else than where it stands.
    func set(_ change: (inout Pose) -> Void) {
        var pose = goal
        change(&pose)
        now = pose.numbers
        speed = speed.map { _ in 0 }
        apply()
    }
    func settle() {
        now = goal.numbers
        speed = speed.map { _ in 0 }
        delay = 0
        apply()
    }

    /// The corners of everything it holds, where it's going.
    var corners: [SCNVector3] {
        let spot = SCNNode()
        spot.position = goal.at
        spot.eulerAngles = goal.turn
        spot.scale = SCNVector3(goal.size * goal.stretch.x, goal.size * goal.stretch.y, goal.size * goal.stretch.z)
        return own.map { spot.convertPosition($0, to: nil) }
    }
    private lazy var own: [SCNVector3] = {
        var all: [SCNVector3] = []
        node.enumerateHierarchy { part, _ in
            guard part.geometry != nil else { return }
            let (low, high) = part.boundingBox
            for x in [low.x, high.x] {
                for y in [low.y, high.y] {
                    for z in [low.z, high.z] { all.append(part.convertPosition(SCNVector3(x, y, z), to: node)) }
                }
            }
        }
        return all
    }()

    var isMoving: Bool {
        delay > 0 || zip(now, goal.numbers).contains { abs($0 - $1) > 0.0008 } || speed.contains { abs($0) > 0.002 }
    }

    func advance(_ time: Double) {
        if delay > 0 { delay -= time; return }
        let goals = goal.numbers
        let pull = 92.0, drag = 14.5                         // about 0.65 s, a little past and back
        for i in now.indices {
            speed[i] += (pull * (goals[i] - now[i]) - drag * speed[i]) * time
            now[i] += speed[i] * time
        }
    }

    func apply() {
        let n = now.map { CGFloat($0) }
        node.position = SCNVector3(n[0], n[1], n[2])
        node.eulerAngles = SCNVector3(n[3], n[4], n[5])
        let size = max(n[6], 0.001)
        node.scale = SCNVector3(size * max(n[7], 0.001), size * max(n[8], 0.001), size * max(n[9], 0.001))
        node.opacity = min(max(n[10], 0), 1)
        node.isHidden = node.opacity < 0.01
        // A shadow doesn't fade with what throws it, so it goes before that is out of sight.
        let solid = node.opacity > 0.55
        if solid != hasShadow {
            hasShadow = solid
            for part in casting { part.castsShadow = solid }
        }
    }
}

// MARK: - The things in it

/// Their colors: white things on a white page, graphite ones on a black page.
private struct Look {
    let dark: Bool
    var body: NSColor { NSColor(white: dark ? 0.2 : 0.97, alpha: 1) }
    var metal: NSColor { NSColor(white: dark ? 0.27 : 0.9, alpha: 1) }
    var well: NSColor { NSColor(white: dark ? 0.11 : 0.8, alpha: 1) }
    var key: NSColor { NSColor(white: dark ? 0.17 : 0.99, alpha: 1) }
    var ink: NSColor { dark ? .white : NSColor(white: 0.09, alpha: 1) }
    var trackOff: NSColor { NSColor(white: dark ? 0.2 : 0.86, alpha: 1) }
    var night: NSColor { NSColor(white: dark ? 0.13 : 0.1, alpha: 1) }
}

@MainActor
enum Solid {
    static func material(_ contents: Any) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .lambert
        material.diffuse.contents = contents
        material.diffuse.mipFilter = .linear
        material.diffuse.maxAnisotropy = 8
        return material
    }

    /// A slab lying flat around its middle, with round corners and a softened edge.
    static func slab(_ width: CGFloat, _ depth: CGFloat, _ height: CGFloat, corner: CGFloat, edge: CGFloat = 0.02, _ color: NSColor) -> SCNNode {
        let path = NSBezierPath(roundedRect: NSRect(x: -width / 2, y: -depth / 2, width: width, height: depth), xRadius: corner, yRadius: corner)
        path.flatness = 0.002
        let shape = SCNShape(path: path, extrusionDepth: height)
        shape.chamferRadius = min(edge, height / 2)
        shape.materials = [material(color)]
        let node = SCNNode(geometry: shape)
        node.eulerAngles.x = -.pi / 2
        let holder = SCNNode()
        holder.addChildNode(node)
        return holder
    }

    /// A picture lying flat, its top to the back.
    static func picture(_ contents: Any, _ width: CGFloat, _ depth: CGFloat, corner: CGFloat, at y: CGFloat) -> SCNNode {
        let plane = SCNPlane(width: width, height: depth)
        plane.cornerRadius = corner
        plane.cornerSegmentCount = 16
        plane.materials = [material(contents)]
        let node = SCNNode(geometry: plane)
        node.eulerAngles.x = -.pi / 2
        node.position.y = y
        node.castsShadow = false
        return node
    }

    static func draw(_ width: CGFloat, _ height: CGFloat, _ scale: CGFloat = 1, _ drawing: (CGContext) -> Void) -> CGImage? {
        let context = CGContext(data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let context else { return nil }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        drawing(context)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    static func fill(_ picture: CGImage, in box: CGRect, corner: CGFloat, of context: CGContext) {
        let size = CGSize(width: picture.width, height: picture.height)
        let scale = max(box.width / size.width, box.height / size.height)
        let full = CGSize(width: size.width * scale, height: size.height * scale)
        context.saveGState()
        context.addPath(CGPath(roundedRect: box, cornerWidth: corner, cornerHeight: corner, transform: nil))
        context.clip()
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: box.midX - full.width / 2, y: box.midY - full.height / 2, width: full.width, height: full.height))
        context.restoreGState()
    }

    static func text(_ words: String, _ font: NSFont, _ color: NSColor, at point: CGPoint, width: CGFloat = .infinity, centered: Bool = false) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let line = NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
        let size = line.size()
        let fit = min(size.width + 1, width)
        line.draw(in: NSRect(x: centered ? point.x - fit / 2 : point.x, y: point.y - size.height / 2, width: fit, height: size.height))
    }

    fileprivate static func key(_ legend: String, look: Look) -> SCNNode {
        let node = SCNNode()
        let foot = slab(1.42, 1.42, 0.16, corner: 0.34, edge: 0.03, look.well)
        foot.position.y = 0.08
        let cap = slab(1.26, 1.26, 0.56, corner: 0.3, edge: 0.09, look.key)
        cap.position.y = 0.42
        node.addChildNode(foot)
        node.addChildNode(cap)
        if let face = draw(256, 256, 1, { _ in text(legend, .skelf(124, .medium), look.ink, at: CGPoint(x: 128, y: 128), centered: true) }) {
            node.addChildNode(picture(face, 1.0, 1.0, corner: 0, at: 0.705))
        }
        return node
    }
}

/// A switch for one of the settings, its icon on the knob.
@MainActor
private final class Switch {
    let body: Mover
    let knob: Mover
    private let track: SCNMaterial?, top: SCNMaterial?
    private let signs: [SCNNode]
    private let look: Look

    init(_ icon: Icon, isOn: Bool, look: Look) {
        self.look = look
        let base = Solid.slab(3.6, 1.64, 0.4, corner: 0.82, edge: 0.1, look.ink)
        base.childNodes.first?.position.y = 0.2
        track = base.childNodes.first?.geometry?.firstMaterial
        let cap = Solid.slab(2.1, 1.34, 0.46, corner: 0.67, edge: 0.13, .white)
        top = cap.childNodes.first?.geometry?.firstMaterial
        signs = [NSColor(white: 0.09, alpha: 1), .white].map { color in    // on white, and on a black knob
            let sign = Solid.draw(192, 192) { _ in icon.draw(at: NSPoint(x: 96, y: 96), side: 150, color: color) }
            return Solid.picture(sign as Any, 0.78, 0.78, corner: 0, at: 0.235)
        }
        signs.forEach(cap.addChildNode)
        knob = Mover(cap)
        base.addChildNode(cap)
        body = Mover(base)
        turn(on: isOn)
        knob.settle()
    }

    func turn(on: Bool) {
        knob.to(delay: 0) { $0.at = SCNVector3(on ? 0.6 : -0.6, 0.56, 0) }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.25
        track?.diffuse.contents = on ? look.ink : look.trackOff
        // White on black: a switch that's on has a black knob there, as in the app.
        top?.diffuse.contents = on && look.dark ? NSColor(white: 0.09, alpha: 1) : .white
        signs[0].opacity = on && look.dark ? 0 : 1
        signs[1].opacity = on && look.dark ? 1 : 0
        SCNTransaction.commit()
    }
}

/// A skill's card and the block it lies on.
@MainActor
private final class Card {
    let body: Mover
    let block: Mover
    private let name: String
    private let face: SCNNode

    init(_ card: OnboardingWorld.Face, index: Int, look: Look) {
        name = card.name
        let node = Solid.slab(1, 1.333, 0.06, corner: 0.13, edge: 0.012, look.body)
        face = Solid.picture(CardFace.drawing(card.name, card.picture) as Any, 0.985, 1.318, corner: 0.124, at: 0.032)
        node.addChildNode(face)
        body = Mover(node)
        block = Mover(Solid.slab(1, 1.333, 1, corner: 0.13, edge: 0.012, look.body))
    }

    func show(_ picture: CGImage) { face.geometry?.firstMaterial?.diffuse.contents = CardFace.drawing(name, picture) }
}

/// A MacBook with Skelf open on it.
@MainActor
private final class Laptop {
    static let width: CGFloat = 5.4, depth: CGFloat = 3.7
    static let hinge = SCNVector3(0, 0.2, -depth / 2 + 0.06)
    static let lean: CGFloat = 0.24, tallLid: CGFloat = 3.55

    /// Where one of the ten cards on the screen is, or as far off the screen in front of it.
    static func place(_ index: Int, out: CGFloat) -> SCNVector3 {
        let box = slot(index)
        let up = tallLid / 2 + (box.midY - 326) * 0.005, front = 0.05 + out
        return SCNVector3((box.midX - 513) * 0.005, hinge.y + up * cos(lean) + front * sin(lean),
                          hinge.z - up * sin(lean) + front * cos(lean))
    }
    private static func slot(_ i: Int) -> CGRect { CGRect(x: 26 + (i % 5) * 197, y: 322 - (i / 5) * 268, width: 186, height: 250) }

    let body: Mover
    let lid: Mover

    init(faces: [OnboardingWorld.Face], look: Look) {
        let base = SCNNode()
        let deck = Solid.slab(Self.width, Self.depth, 0.2, corner: 0.3, edge: 0.035, look.metal)
        deck.position.y = 0.1
        base.addChildNode(deck)
        // The keyboard: one drawing of the well, the keys standing in it.
        let well = Solid.slab(4.7, 1.72, 0.012, corner: 0.1, edge: 0.004, look.well)
        well.position = SCNVector3(0, 0.203, -0.6)
        base.addChildNode(well)
        let rows: [[CGFloat]] = [[CGFloat](repeating: 1, count: 14), [1.5] + [CGFloat](repeating: 1, count: 12) + [0.5], [1.75] + [CGFloat](repeating: 1, count: 10) + [2.25].map { $0 - 0 },
                                 [2.25] + [CGFloat](repeating: 1, count: 9) + [2.75], [1, 1, 1, 1.25, 5, 1.25, 1, 2.5]]
        let unit: CGFloat = 4.54 / 14, tall: CGFloat = 0.312
        for (r, row) in rows.enumerated() {
            var x: CGFloat = -4.54 / 2
            for share in row {
                let wide = share * unit
                let key = Solid.slab(wide - 0.045, tall - 0.045, 0.05, corner: 0.05, edge: 0.012, look.key)
                key.position = SCNVector3(x + wide / 2, 0.228, -0.6 - 0.624 + CGFloat(r) * tall)
                key.childNodes.first?.castsShadow = false
                base.addChildNode(key)
                x += wide
            }
        }
        let pad = Solid.slab(1.75, 1.02, 0.01, corner: 0.09, edge: 0.003, look.dark ? NSColor(white: 0.24, alpha: 1) : NSColor(white: 0.95, alpha: 1))
        pad.position = SCNVector3(0, 0.202, 0.98)
        base.addChildNode(pad)

        // The lid stands on its hinge; lying flat its screen would look up, its top to the back.
        let cover = SCNNode()
        let shell = Solid.slab(Self.width, Self.tallLid, 0.09, corner: 0.28, edge: 0.03, look.metal)
        shell.position = SCNVector3(0, 0, -Self.tallLid / 2)
        cover.addChildNode(shell)
        let glass = Solid.picture(NSColor(white: 0.03, alpha: 1), Self.width - 0.07, Self.tallLid - 0.07, corner: 0.25, at: 0.047)
        glass.position.z = -Self.tallLid / 2
        cover.addChildNode(glass)
        let screen = Solid.picture(Self.window(faces, look: look) as Any, Self.width - 0.27, Self.tallLid - 0.29, corner: 0.14, at: 0.05)
        screen.position.z = -Self.tallLid / 2
        cover.addChildNode(screen)
        let upright = SCNNode()                              // turned up: 0 is straight, less leans back
        upright.addChildNode(cover)
        cover.eulerAngles.x = .pi / 2
        lid = Mover(upright)
        lid.to(delay: 0) { $0.at = Self.hinge; $0.turn.x = -Self.lean }
        lid.settle()                                         // open, so it's measured as it will stand
        base.addChildNode(upright)
        body = Mover(base)
    }

    /// Skelf's first page.
    private static func window(_ faces: [OnboardingWorld.Face], look: Look) -> CGImage? {
        Solid.draw(1026, 652) { context in
            context.setFillColor(CGColor(gray: look.dark ? 0.065 : 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 1026, height: 652))
            for (i, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
                context.setFillColor(color.cgColor)
                context.fillEllipse(in: CGRect(x: 22 + i * 24, y: 610, width: 15, height: 15))
            }
            Solid.text("Skelf", .skelf(28, .bold), look.ink, at: CGPoint(x: 513, y: 616), centered: true)
            for i in 0..<10 where !faces.isEmpty {
                let box = slot(i)
                context.saveGState()
                context.setAlpha(look.dark ? 0.35 : 0.3)     // the cards in front are these
                Solid.fill(faces[i % faces.count].picture, in: box, corner: 24, of: context)
                context.restoreGState()
            }
        }
    }
}

/// Claude Code, waiting for a command.
@MainActor
private final class Prompt {
    let body: Mover
    let command: String
    private let face: SCNNode
    private let size = CGSize(width: 1000, height: 640)

    init(command: String, look: Look) {
        self.command = command
        let node = Solid.slab(4.6, 2.944, 0.16, corner: 0.26, edge: 0.03, look.night)
        node.childNodes.first?.position.y = 0.08
        face = Solid.picture(NSColor.clear, 4.6, 2.944, corner: 0.24, at: 0.163)
        node.addChildNode(face)
        body = Mover(node)
        type(0)
    }

    /// Shows so many letters of the command, and whether that's a change.
    @discardableResult
    func type(_ letters: Int) -> Bool {
        let shown = String(command.prefix(max(0, letters)))
        face.geometry?.firstMaterial?.diffuse.contents = Solid.draw(size.width, size.height) { context in
            for i in 0..<3 {
                context.setFillColor(CGColor(gray: 1, alpha: 0.22))
                context.fillEllipse(in: CGRect(x: 44 + i * 42, y: 572, width: 24, height: 24))
            }
            let box = CGRect(x: 44, y: 232, width: 912, height: 190)
            context.addPath(CGPath(roundedRect: box, cornerWidth: 44, cornerHeight: 44, transform: nil))
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.28))
            context.setLineWidth(4)
            context.strokePath()
            let font = NSFont.monospacedSystemFont(ofSize: 78, weight: .medium)
            Solid.text("›", font, NSColor(white: 1, alpha: 0.45), at: CGPoint(x: 84, y: 330))
            Solid.text(shown, font, .white, at: CGPoint(x: 160, y: 327), width: 720)
            let end = min(160 + (shown as NSString).size(withAttributes: [.font: font]).width, 880)
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: end + 8, y: 283, width: 7, height: 88))
        }
        return true
    }
}

/// The menu, as it opens from the menu bar.
@MainActor
private final class Menu {
    let body: Mover

    init(faces: [OnboardingWorld.Face], look: Look) {
        let holder = SCNNode()
        let slab = Solid.slab(4.1, 3.9, 0.18, corner: 0.36, edge: 0.05, look.body)
        let drawing = Solid.draw(820, 780) { context in
            let rows = CGRect(x: 34, y: 34, width: 752, height: 570)
            context.addPath(CGPath(roundedRect: CGRect(x: 34, y: 640, width: 752, height: 100), cornerWidth: 50, cornerHeight: 50, transform: nil))
            context.addPath(CGPath(roundedRect: rows, cornerWidth: 50, cornerHeight: 50, transform: nil))
            context.setFillColor(CGColor(gray: look.dark ? 1 : 0, alpha: look.dark ? 0.07 : 0.05))
            context.fillPath()
            let quiet = look.ink.withAlphaComponent(0.5)
            context.setStrokeColor(quiet.cgColor)
            context.setLineWidth(7)
            context.setLineCap(.round)
            context.strokeEllipse(in: CGRect(x: 74, y: 680, width: 32, height: 32))
            context.move(to: CGPoint(x: 102, y: 684)); context.addLine(to: CGPoint(x: 114, y: 672)); context.strokePath()
            Solid.text("Search", .skelf(42), quiet, at: CGPoint(x: 140, y: 691))
            for (i, face) in faces.prefix(4).enumerated() {
                let middle = rows.maxY - 71 - CGFloat(i) * 142.5
                Solid.fill(face.picture, in: CGRect(x: 62, y: middle - 46, width: 92, height: 92), corner: 24, of: context)
                Solid.text(face.name, .skelf(46), look.ink, at: CGPoint(x: 184, y: middle + 1), width: 570)
                if i > 0 {
                    context.setFillColor(look.ink.withAlphaComponent(0.1).cgColor)
                    context.fill(CGRect(x: 62, y: middle + 71, width: 696, height: 2))
                }
            }
        }
        slab.addChildNode(Solid.picture(drawing as Any, 4.1, 3.9, corner: 0.34, at: 0.093))
        // It stands, leaning back a little.
        slab.eulerAngles.x = .pi / 2 - 0.1
        slab.position.y = 1.95
        holder.addChildNode(slab)
        body = Mover(holder)
    }
}
