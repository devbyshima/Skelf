// Grid item views: the painting art view, row thumbnail, skill + folder cards, and the glass controls.

import AppKit
import CoreImage
import SwiftUI
import Observation
import QuartzCore
import CoreServices
import ServiceManagement
import Carbon.HIToolbox

// A soft drop shadow that keeps white card/banner text legible over bright or busy artwork.
func legibilityShadow() -> NSShadow {
    let s = NSShadow()
    s.shadowColor = NSColor.black.withAlphaComponent(0.6)
    s.shadowBlurRadius = 4
    s.shadowOffset = NSSize(width: 0, height: -1)
    return s
}

final class SkillArtView: NSView {
    private let imageLayer = CALayer()
    /// The selection's border. At rest a hairline keeps the edge of a white cover on the white page,
    /// and of a black one on the black page.
    var ring = false { didSet { drawEdge() } }
    private func drawEdge() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderColor = (ring ? NSColor.white.withAlphaComponent(0.9) : Theme.edge).cgColor
        }
        layer?.borderWidth = ring ? 2 : 1
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); drawEdge() }
    private static var gradientCache: [String: CGImage] = [:]
    /// Whether the picture is light where the card's words are, and where its buttons are. The glass
    /// over it is light or dark to match, so what is written on it always reads.
    private(set) var lightAtFoot = false
    private(set) var lightAtTop = false
    var onPicture: (() -> Void)?

    private func show(_ picture: CGImage?) {
        imageLayer.contents = picture
        guard let picture else { return }
        (lightAtTop, lightAtFoot) = Self.lightness(of: picture)
        onPicture?()
    }

    /// Looks at the part of the picture a card shows: its top right corner and its foot. `aspect` is
    /// the height of what shows it, for a width of 1.
    static func lightness(of picture: CGImage, aspect: CGFloat = CardFlowLayout.aspect) -> (top: Bool, foot: Bool) {
        let n = 12
        var dots = [UInt8](repeating: 0, count: n * n)
        let drawn = dots.withUnsafeMutableBytes { bytes -> Bool in
            guard let c = CGContext(data: bytes.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.interpolationQuality = .low
            // What doesn't fit is cut off on both sides.
            let w = CGFloat(picture.width), h = CGFloat(picture.height)
            let scale = max(CGFloat(n) / w, CGFloat(n) * aspect / h)
            let size = CGSize(width: w * scale, height: h * scale / aspect)
            c.draw(picture, in: CGRect(x: (CGFloat(n) - size.width) / 2, y: (CGFloat(n) - size.height) / 2, width: size.width, height: size.height))
            return true
        }
        guard drawn else { return (false, false) }
        func mean(rows: Range<Int>, columns: Range<Int>) -> Double {
            let all = rows.flatMap { row in columns.map { Double(dots[row * n + $0]) / 255 } }
            return all.reduce(0, +) / Double(all.count)
        }
        return (mean(rows: 0..<2, columns: 7..<n) > 0.55, mean(rows: 8..<n, columns: 0..<n) > 0.55)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        imageLayer.contentsGravity = .resizeAspectFill
        imageLayer.masksToBounds = true
        imageLayer.minificationFilter = .trilinear      // small copies stay as clean as large ones
        imageLayer.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull()]   // it goes where the card goes, at once
        layer?.addSublayer(imageLayer)
        drawEdge()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        // Not its frame: that would make the picture too small for the card when it's zoomed in right now.
        imageLayer.bounds = bounds
        imageLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    func setGradient(_ name: String, monogram: Bool = true) {
        show(Self.gradientImage(name, monogram: monogram))
    }
    /// Who a skill is from, small, until there is a photo. Nobody means this Mac.
    func setProfile(_ name: String?) { show(Self.profileImage(name)) }
    func setAvatar(_ image: NSImage) { show(image.cgImage(forProposedRect: nil, context: nil, hints: nil)) }

    /// Whose folder it is, on a whole card.
    func setCreator(_ login: String, _ image: NSImage) {
        let key = "creator#" + login
        if let made = Self.gradientCache[key] { return show(made) }
        guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let card = Self.creatorImage(picture)
        Self.gradientCache[key] = card
        show(card)
    }

    enum Coming { case atOnce, soft, asNew }
    /// A skill's own picture. One that has just been downloaded comes with a light sweep across it.
    func setPicture(_ picture: CGImage, _ coming: Coming = .atOnce) {
        if coming != .atOnce {
            let fade = CATransition(); fade.type = .fade; fade.duration = coming == .soft ? 0.18 : 0.45
            imageLayer.add(fade, forKey: "contents")
        }
        show(picture)
        if coming == .asNew { shimmerOnce() }
    }
    /// Nothing but the card, for the blink of an eye it takes to get a picture ready.
    func clear() { imageLayer.contents = nil }

    /// A one-shot diagonal highlight sweep across the card (when its art finishes loading).
    func shimmerOnce() {
        guard bounds.width > 1, !AppSettings.shared.reduceMotion else { return }
        let band = CAGradientLayer()
        let w = bounds.width * 0.55
        band.frame = CGRect(x: 0, y: -bounds.height * 0.25, width: w, height: bounds.height * 1.5)
        band.startPoint = CGPoint(x: 0, y: 0.5); band.endPoint = CGPoint(x: 1, y: 0.5)
        band.colors = [NSColor.clear.cgColor, NSColor.white.withAlphaComponent(0.28).cgColor, NSColor.clear.cgColor]
        band.locations = [0, 0.5, 1]
        band.transform = CATransform3DMakeRotation(.pi / 7, 0, 0, 1)
        band.compositingFilter = "screenBlendMode"
        layer?.addSublayer(band)
        let sweep = CABasicAnimation(keyPath: "position.x")
        sweep.fromValue = -w; sweep.toValue = bounds.width + w
        sweep.duration = 0.85
        sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        band.add(sweep, forKey: "shimmer")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { band.removeFromSuperlayer() }
    }

    /// Gently zoom only the artwork (not the glass on it) — a parallax lift on card hover.
    func setHoverZoom(_ on: Bool) {
        guard !AppSettings.shared.reduceMotion else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            ctx.allowsImplicitAnimation = true
            imageLayer.transform = on ? CATransform3DMakeScale(1.06, 1.06, 1) : CATransform3DIdentity
        }
    }
    func resetZoom() { imageLayer.transform = CATransform3DIdentity }
    func setFavoritesArt(_ picture: CGImage?) { show(Self.favoritesImage(picture)) }
    func setThemedFallback(_ skill: Skill) { show(Self.themedImage(skill)) }
    func setMosaic(_ cg: CGImage) { show(cg) }

    // Shared art canvas, a 320×429 card unless told otherwise. The `draw` closure does only the unique
    // drawing for each generator. Always as sharp as a Retina display, whichever one the app is on.
    private static func render(_ size: CGSize = CGSize(width: 320, height: 429), _ draw: (CGSize) -> Void) -> CGImage {
        let scale: CGFloat = 2.5
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return .empty }
        context.scaleBy(x: scale, y: scale)
        context.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.current?.imageInterpolation = .high
        draw(size)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage() ?? .empty
    }

    // The seed-derived two-stop gradient backdrop shared by the mosaic / themed / gradient cards.
    private static func drawGradient(seed: String, angle: CGFloat, in size: CGSize) {
        let cols = Palette.gradientColors(seed).compactMap { NSColor(cgColor: $0) }
        if cols.count >= 2, let g = NSGradient(starting: cols[0], ending: cols[1]) {
            g.draw(in: NSRect(origin: .zero, size: size), angle: angle)
        }
    }

    // An album-cover-style 2×2 collage of a custom folder's skill art (over a gradient that
    // shows through any empty quadrants).
    static func mosaicImage(_ images: [CGImage], seed: String) -> CGImage {
        render { size in
            drawGradient(seed: seed, angle: 55, in: size)
            let hw = size.width / 2, hh = size.height / 2
            let quads = [NSRect(x: 0, y: hh, width: hw, height: hh), NSRect(x: hw, y: hh, width: hw, height: hh),
                         NSRect(x: 0, y: 0, width: hw, height: hh), NSRect(x: hw, y: 0, width: hw, height: hh)]
            // A single skill fills the whole tile; otherwise lay up to four into the quadrants.
            if images.count == 1 {
                drawAspectFill(images[0], in: NSRect(origin: .zero, size: size))
            } else {
                for (i, cg) in images.prefix(4).enumerated() { drawAspectFill(cg, in: quads[i]) }
            }
        }
    }
    private static func drawAspectFill(_ cg: CGImage, in rect: NSRect) {
        NSGraphicsContext.current?.saveGraphicsState()
        NSBezierPath(rect: rect).addClip()
        let iw = CGFloat(cg.width), ih = CGFloat(cg.height)
        let s = max(rect.width / iw, rect.height / ih)
        let w = iw * s, h = ih * s
        NSImage(cgImage: cg, size: NSSize(width: iw, height: ih))
            .draw(in: NSRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
        NSGraphicsContext.current?.restoreGraphicsState()
    }

    // Generated per-skill fallback art: a gradient seeded by the skill's id (so it's
    // unique to that skill) overlaid with a faint purpose-matched icon.
    private static var themedCache: [String: CGImage] = [:]
    static func themedImage(_ skill: Skill) -> CGImage {
        if let c = themedCache[skill.id] { return c }
        let cg = render { size in
            drawGradient(seed: skill.id, angle: 55, in: size)
            artIcon(for: skill).draw(at: NSPoint(x: size.width / 2, y: size.height * 0.64), side: size.width * 0.44,
                                     color: NSColor(white: 1, alpha: 0.3))
        }
        themedCache[skill.id] = cg
        return cg
    }

    /// The Favorites card: a star cut out of black, with one of the favorites' own pictures behind it.
    /// Without a picture the star is white.
    static func favoritesImage(_ picture: CGImage?) -> CGImage {
        render { size in
            NSColor(white: 0.04, alpha: 1).setFill()
            NSRect(origin: .zero, size: size).fill()
            let center = CGPoint(x: size.width / 2, y: size.height * 0.61), radius: CGFloat = 100
            let points = CGMutablePath()
            for i in 0..<10 {
                let angle = CGFloat(i) * .pi / 5, reach = i.isMultiple(of: 2) ? radius : radius / 2
                let point = CGPoint(x: center.x + reach * sin(angle), y: center.y + reach * cos(angle))
                if i == 0 { points.move(to: point) } else { points.addLine(to: point) }
            }
            points.closeSubpath()
            let star = points.union(points.copy(strokingWithWidth: 34, lineCap: .round, lineJoin: .round, miterLimit: 1))
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            context.addPath(star)
            guard let picture else {
                context.setFillColor(.white)
                return context.fillPath()
            }
            context.clip()
            drawAspectFill(picture, in: star.boundingBoxOfPath)
        }
    }

    /// How much light and color a picture has, from 0 to 1. A planet in the dark would leave half a star.
    static func glow(of picture: CGImage) -> Double {
        let n = 16
        var dots = [UInt8](repeating: 0, count: n * n * 4)
        dots.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            context?.draw(picture, in: CGRect(x: 0, y: 0, width: n, height: n))
        }
        var sum = 0.0
        for dot in stride(from: 0, to: dots.count, by: 4) {
            let high = Double(max(dots[dot], dots[dot + 1], dots[dot + 2])), low = Double(min(dots[dot], dots[dot + 1], dots[dot + 2]))
            if high > 50 { sum += 0.4 + 0.6 * (high - low) / high }
        }
        return sum / Double(n * n)
    }

    /// A folder's card with its creator's picture. A photo fills the card. A logo on one color gets a card
    /// of that color, where it's whole.
    private static func creatorImage(_ picture: CGImage) -> CGImage {
        render { size in
            let card = NSRect(origin: .zero, size: size), dots = Dots(of: picture)
            guard let (color, logo) = ground(of: picture, dots) else {
                return drawAspectFill(enlarged(whole(picture, dots), toFill: size, isPlain: dots.isPlain), in: card)
            }
            color.setFill()
            card.fill()
            // The logo itself as wide or as high as it may be, in the middle of what's above the name.
            let scale = min(size.width * 0.6 / logo.width, size.height * 0.44 / logo.height)
            drawAspectFill(picture, in: NSRect(x: size.width / 2 - logo.midX * scale, y: size.height * 0.57 - logo.midY * scale,
                                               width: scale, height: scale * CGFloat(picture.height) / CGFloat(picture.width)))
        }
    }
    /// A picture as 100 by 100 dots of red, green, blue and alpha, from the top left.
    private struct Dots {
        let n = 100
        private var all: [UInt8]
        init(of picture: CGImage) {
            all = [UInt8](repeating: 0, count: n * n * 4)
            let n = n
            all.withUnsafeMutableBytes { bytes in
                let context = CGContext(data: bytes.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                context?.draw(picture, in: CGRect(x: 0, y: 0, width: n, height: n))
            }
        }
        subscript(_ x: Int, _ y: Int) -> [Int] { (0..<4).map { Int(all[(y * n + x) * 4 + $0]) } }
        func color(_ x: Int, _ y: Int) -> NSColor {
            let dot = self[x, y].map { CGFloat($0) / 255 }
            return NSColor(srgbRed: dot[0], green: dot[1], blue: dot[2], alpha: 1)
        }
        /// Whether its colors only ever change slowly: no edge anywhere on it.
        var isPlain: Bool {
            let row = n * 4
            for at in 0..<all.count - row where at % row < row - 4 {
                let here = Int(all[at])
                if abs(here - Int(all[at + 4])) > 10 || abs(here - Int(all[at + row])) > 10 { return false }
            }
            return true
        }
    }
    /// A round picture has see-through corners, where its own colors go on.
    private static func whole(_ picture: CGImage, _ dots: Dots) -> CGImage {
        guard let corner = dots[1, 1].last, corner < 200 else { return picture }
        return render(CGSize(width: CGFloat(picture.width) / 2.5, height: CGFloat(picture.height) / 2.5)) { size in
            let all = NSRect(origin: .zero, size: size)
            NSGradient(starting: dots.color(dots.n / 2, dots.n - 5), ending: dots.color(dots.n / 2, 4))?.draw(in: all, angle: 90)
            drawAspectFill(picture, in: all)
        }
    }
    private static let enlarger = CIContext()
    /// GitHub has no picture larger than 460 pixels, too few for a card. Made larger this way its edges stay
    /// clean. One with nothing but colors has no edges, and is smoothed: larger, the squares a JPEG is made of would show.
    private static func enlarged(_ picture: CGImage, toFill size: CGSize, isPlain: Bool) -> CGImage {
        let scale = max(size.width / CGFloat(picture.width), size.height / CGFloat(picture.height)) * 2.5
        guard scale > 1 else { return picture }
        var image = CIImage(cgImage: picture).clampedToExtent()
        if isPlain { image = image.applyingGaussianBlur(sigma: 12) }
        image = image.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale])
        if !isPlain { image = image.applyingFilter("CIUnsharpMask", parameters: [kCIInputRadiusKey: scale, kCIInputIntensityKey: 0.5]) }
        let whole = CGRect(x: 0, y: 0, width: (CGFloat(picture.width) * scale).rounded(.down), height: (CGFloat(picture.height) * scale).rounded(.down))
        return enlarger.createCGImage(image, from: whole) ?? picture
    }
    /// The one color all around a picture, if there is one, and where on it the logo is, as parts of its
    /// width from the bottom left. Around a see-through one it's the card's black.
    private static func ground(of picture: CGImage, _ dots: Dots) -> (color: NSColor, logo: NSRect)? {
        let n = dots.n
        let edge = (1..<n - 1).flatMap { [dots[$0, 1], dots[$0, n - 2], dots[1, $0], dots[n - 2, $0]] }
        let middle = edge.sorted { $0.reduce(0, +) < $1.reduce(0, +) }[edge.count / 2]
        func differs(_ one: [Int]) -> Bool { zip(one, middle).contains { abs($0 - $1) > 14 } }
        guard edge.filter(differs).count * 16 < edge.count else { return nil }

        var left = n, right = -1, top = n, bottom = -1
        for y in 0..<n {
            for x in 0..<n where differs(dots[x, y]) {
                left = min(left, x); right = max(right, x)
                top = min(top, y); bottom = max(bottom, y)
            }
        }
        // One color and nothing on it is a picture to fill the card with, like a photo.
        guard right >= left, bottom >= top else { return nil }
        let part = 1 / CGFloat(n), tall = CGFloat(picture.height) / CGFloat(picture.width)
        let logo = NSRect(x: CGFloat(left) * part, y: CGFloat(n - 1 - bottom) * part * tall,
                          width: CGFloat(right - left + 1) * part, height: CGFloat(bottom - top + 1) * part * tall)
        guard middle[3] > 240 else { return (NSColor(white: 0.04, alpha: 1), logo) }
        return (NSColor(srgbRed: CGFloat(middle[0]) / 255, green: CGFloat(middle[1]) / 255, blue: CGFloat(middle[2]) / 255, alpha: 1), logo)
    }

    /// The profile picture of someone whose own isn't there, as small as it is shown: two letters, or this
    /// Mac with one of the pictures on its screen for a skill that is nobody's but the Mac's. 36 by 36.
    static func profileImage(_ name: String?) -> CGImage {
        let key = "profile#" + (name ?? "")
        if let made = gradientCache[key] { return made }
        let image = render(CGSize(width: 144, height: 144)) { size in
            let tile = NSRect(origin: .zero, size: size), paper = NSColor(white: 0.98, alpha: 1)
            NSGradient(starting: NSColor(white: 0.09, alpha: 1), ending: NSColor(white: 0.2, alpha: 1))?.draw(in: tile, angle: 90)
            guard name == nil else {
                let letters = NSAttributedString(string: Palette.initials(name ?? ""), attributes: [
                    .font: NSFont.skelf(size.width * 0.42, .bold), .foregroundColor: paper])
                let box = letters.boundingRect(with: size, options: .usesDeviceMetrics)
                return letters.draw(with: NSRect(x: tile.midX - box.midX, y: tile.midY - box.midY, width: 0, height: 0), options: .usesDeviceMetrics)
            }
            // Drawn for a tile of 36, from the bottom left.
            let scale = NSAffineTransform()
            scale.scale(by: size.width / 36)
            scale.concat()
            paper.setFill()
            NSBezierPath(roundedRect: NSRect(x: 7.4, y: 13.3, width: 21.2, height: 14.8), xRadius: 2.8, yRadius: 2.8).fill()
            let base = NSBezierPath()
            base.move(to: NSPoint(x: 4.4, y: 11.8))
            base.line(to: NSPoint(x: 31.6, y: 11.8))
            base.line(to: NSPoint(x: 31.6, y: 11.2))
            base.appendArc(from: NSPoint(x: 31.6, y: 8.6), to: NSPoint(x: 29, y: 8.6), radius: 2.6)
            base.line(to: NSPoint(x: 7, y: 8.6))
            base.appendArc(from: NSPoint(x: 4.4, y: 8.6), to: NSPoint(x: 4.4, y: 11.2), radius: 2.6)
            base.close()
            base.fill()
            NSColor(white: 0.72, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 15, y: 10.7, width: 6, height: 1.1), xRadius: 0.55, yRadius: 0.55).fill()
            let screen = NSRect(x: 8.6, y: 14.5, width: 18.8, height: 12.4)
            NSBezierPath(roundedRect: screen, xRadius: 1.6, yRadius: 1.6).addClip()
            guard let card = CardFace.bundled("write"),
                  let sky = card.cropping(to: CGRect(x: 0, y: card.height / 10, width: card.width, height: card.height / 2)) else { return }
            drawAspectFill(sky, in: screen)
        }
        gradientCache[key] = image
        return image
    }

    static func gradientImage(_ name: String, monogram: Bool) -> CGImage {
        let key = name + (monogram ? "#m" : "")
        if let c = gradientCache[key] { return c }
        return render { size in
            drawGradient(seed: name, angle: 55, in: size)
            if monogram {
                let initials = Palette.initials(name) as NSString
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.skelf(size.width * 0.46, .bold),
                    .foregroundColor: NSColor.white.withAlphaComponent(0.17)]
                let ss = initials.size(withAttributes: attrs)
                initials.draw(at: NSPoint(x: (size.width - ss.width) / 2, y: size.height * 0.46), withAttributes: attrs)
            }
        }
    }
}

private extension CGImage {
    static var empty: CGImage {
        let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return ctx.makeImage()!
    }
}

// A small rounded thumbnail for menu-bar popover rows (a skill's painting, or a folder's
// creator avatar) — same art the grid cards use, shrunk to a 30pt square.
final class RowThumb: NSView {
    private let img = CALayer()
    override init(frame f: NSRect) {
        super.init(frame: f)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        img.contentsGravity = .resizeAspectFill
        img.minificationFilter = .trilinear
        img.actions = ["bounds": NSNull(), "position": NSNull()]
        layer?.addSublayer(img)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() { super.layout(); img.frame = bounds }
    func setCG(_ c: CGImage?) { img.contents = c }
    func setImage(_ image: NSImage) {
        var r = CGRect(origin: .zero, size: image.size)
        img.contents = image.cgImage(forProposedRect: &r, context: nil, hints: nil)
    }
}

// The card's root view: rounded, with a soft drop shadow that fades in on hover. What is on the card
// is in `content`, so the card can take a new size at once and have its content catch up (`CardSizer`).
final class CardRootView: NSView {
    static let corner: CGFloat = 22
    let content = NSView()
    private var isHeld = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        autoresizesSubviews = false
        addSubview(content)
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOffset = CGSize(width: 0, height: -6)
        layer?.shadowRadius = 16
        layer?.shadowOpacity = 0
    }
    required init?(coder: NSCoder) { fatalError() }

    /// How much wider the card is than what's on it was made for.
    var stretch: CGFloat { content.frame.width > 1 ? bounds.width / content.frame.width : 1 }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: Self.corner, cornerHeight: Self.corner, transform: nil)
        if content.frame.width > 1, stretch != 1 {
            fit()
            CardSizer.shared.add(self)
        } else { settle() }
    }
    /// Places everything on the card for the size it has.
    func settle() {
        CardSizer.shared.remove(self)
        if content.frame.size != bounds.size { content.frame = bounds }
        fit()
    }
    private func fit() {
        guard let layer else { return }
        let filled = CATransform3DMakeScale(stretch, stretch, 1)
        layer.sublayerTransform = isHeld ? CATransform3DConcat(filled, centerScale(layer, Self.drawnIn)) : filled
    }

    private static let drawnIn: CGFloat = 0.965
    /// While the window's edge is held the cards draw in a little, and once it's let go they settle
    /// back into the row, those next to the edge first.
    func hold(_ on: Bool, after delay: Double = 0, animated: Bool = true) {
        guard isHeld != on, let layer else { return }
        isHeld = on
        fit()
        guard animated else { return }
        let spring = CASpringAnimation(perceptualDuration: on ? 0.22 : 0.36, bounce: on ? 0 : 0.25)
        spring.keyPath = "sublayerTransform"
        spring.fromValue = centerScale(layer, on ? 1 / Self.drawnIn : Self.drawnIn)
        spring.toValue = CATransform3DIdentity
        spring.isAdditive = true                             // the card goes on changing size meanwhile
        spring.duration = spring.settlingDuration
        spring.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        spring.fillMode = .backwards
        layer.add(spring, forKey: nil)
    }
}

// An NSButton with tactile press feedback: a quick scale-down while held, easing back on
// release (Disney active-state / squash; ~140ms ease-out, honors Reduce Motion). Used wherever
// a button should feel pressable — card controls, the Copy button, the detail sidebar.
final class AnimatedButton: NSButton {
    // The view to scale on click — defaults to self, but glass controls set this to the visible
    // glass circle (scaling the button *inside* the glass doesn't show through the effect).
    weak var pressScaleTarget: NSView?
    override init(frame frameRect: NSRect) { super.init(frame: frameRect); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError() }
    // Click feedback: a momentary spring-pop (squash to 0.9, overshoot back to rest), driven by the
    // *action* — not a held press. springPop only animates the presentation and never touches the
    // model transform, so the button always returns to full size, even when the click opens a modal
    // menu that eats the mouse-up (which previously left the held scale stuck shrunk).
    override func sendAction(_ action: Selector?, to target: Any?) -> Bool {
        springPop((pressScaleTarget ?? self).layer, from: 0.9)
        return super.sendAction(action, to: target)
    }
}

// A Liquid-Glass circular control overlaid on a card (favorite / ⋯).
// A real Liquid-Glass circular control overlaid on a card (favorite / ⋯). To keep a
// gridful of them performant, the card groups its glass controls inside an
// NSGlassEffectContainerView (see makeGlassControls) so they share ONE backdrop
// sampling pass instead of one each.
final class GlassCircleButton: NSView {
    let button = AnimatedButton()
    let glass = NSGlassEffectView()
    init(_ icon: Icon, label: String, target: AnyObject, action: Selector) {
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.imageScaling = .scaleProportionallyDown
        button.image = icon.image(13, label: label)
        button.imagePosition = .imageOnly
        button.focusRingType = .none
        button.target = target
        button.action = action
        button.translatesAutoresizingMaskIntoConstraints = false
        glass.cornerRadius = 15
        glass.contentView = button
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 30),
            heightAnchor.constraint(equalToConstant: 30),
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        button.pressScaleTarget = self      // scale the visible glass circle on press
        light = false
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Light glass with a dark icon over a light picture, and the other way around.
    var light = false {
        didSet {
            glass.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
            button.contentTintColor = GlassPane.ink(light)
        }
    }
}

/// The pane of clear Liquid Glass at the foot of a card. It holds the card's words, and the picture
/// shows through it.
final class GlassPane: NSView {
    /// How far the pane stays from the card's edge. Its corners follow the card's.
    static let margin: CGFloat = 8
    private let glass = NSGlassEffectView()

    init(_ content: NSView) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        glass.style = .clear
        glass.cornerRadius = CardRootView.corner - Self.margin
        glass.contentView = content
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        light = false
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Light glass under dark words over a light picture, and the other way around. The tint is only
    /// what the words need over the busiest pictures.
    var light = false {
        didSet {
            glass.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
            glass.tintColor = light ? NSColor(white: 1, alpha: 0.5) : NSColor(white: 0, alpha: 0.48)
        }
    }
    /// What is written on the glass.
    static func ink(_ light: Bool) -> NSColor { light ? NSColor(srgbRed: 0x17 / 255, green: 0x17 / 255, blue: 0x17 / 255, alpha: 1) : .white }
}

// Group glass controls into one NSGlassEffectContainerView → a single sampling pass.
// container.spacing = 0 keeps each control a distinct perfect circle (no liquid merge).
func makeGlassControls(_ circles: [GlassCircleButton], spacing: CGFloat = 7) -> NSView {
    let row = NSStackView(views: circles)
    row.orientation = .horizontal
    row.spacing = spacing
    row.translatesAutoresizingMaskIntoConstraints = false
    let container = NSGlassEffectContainerView()
    container.spacing = 0
    container.contentView = row
    container.translatesAutoresizingMaskIntoConstraints = false
    return container
}

// MARK: - Grid tile (skill card — creator avatar background, product-card style)

// Shared card-tile behaviour: the art view, the hover-lift animation, and the selection
// border — identical across skill and folder tiles. Subclasses build their own layout in
// loadView, set artKey/onMenu, and override mouse tracking (pressPop stays per-subclass).
class CardGridItem: NSCollectionViewItem {
    let art = SkillArtView()
    var hovering = false
    var artKey = ""
    var onMenu: ((NSView) -> Void)?

    /// The layout knows how large every card is. Without this the collection view asks each one again
    /// on every step of a resize, which takes longer than the rest of the step.
    override func preferredLayoutAttributesFitting(_ attributes: NSCollectionViewLayoutAttributes) -> NSCollectionViewLayoutAttributes { attributes }

    /// The glass and what is written on it, light or dark after the picture under it.
    func matchPicture(_ pane: GlassPane, _ circles: [GlassCircleButton], _ labels: [(NSTextField, CGFloat)]) {
        pane.light = art.lightAtFoot
        for circle in circles { circle.light = art.lightAtTop }
        for (label, alpha) in labels {
            label.textColor = GlassPane.ink(art.lightAtFoot).withAlphaComponent(alpha)
            label.shadow = art.lightAtFoot ? nil : legibilityShadow()
        }
    }

    func resetHover() {
        hovering = false
        view.layer?.transform = CATransform3DIdentity
        view.layer?.shadowOpacity = 0
        view.layer?.zPosition = 0
        art.resetZoom()
    }
    func applyHover() {
        guard let l = view.layer else { return }
        l.zPosition = hovering ? 1 : 0
        NSAnimationContext.runAnimationGroup { ctx in
            let springBack = !hovering && !AppSettings.shared.reduceMotion   // settle with a gentle overshoot on hover-out
            ctx.duration = springBack ? 0.3 : 0.2
            ctx.timingFunction = springBack
                ? CAMediaTimingFunction(controlPoints: 0.34, 1.56, 0.64, 1)
                : CAMediaTimingFunction(name: hovering ? .easeOut : .easeInEaseOut)
            ctx.allowsImplicitAnimation = true
            l.transform = hovering ? centerScale(l, 1.05) : CATransform3DIdentity
            l.shadowOpacity = hovering ? 0.5 : 0.0
        }
        art.setHoverZoom(hovering)
    }
    override var isSelected: Bool {
        didSet {
            art.ring = isSelected
        }
    }
}

final class SkillGridItem: CardGridItem {
    private var favCircle: GlassCircleButton!
    private var menuCircle: GlassCircleButton!
    private let nameLabel = NSTextField(labelWithString: "")
    private let copyButton = AnimatedButton()
    private(set) var skillId = ""
    private var skill: Skill?            // for the Liquid Glass hover tip
    private var isFav = false
    var onToggleFavorite: (() -> Void)?
    var onCopy: (() -> Void)?

    override func loadView() {
        let card = CardRootView(), root = card.content
        art.translatesAutoresizingMaskIntoConstraints = false
        art.layer?.cornerRadius = CardRootView.corner
        root.addSubview(art)

        favCircle = GlassCircleButton(.starOutline, label: "Favorite", target: self, action: #selector(favClicked))
        menuCircle = GlassCircleButton(.more, label: "More", target: self, action: #selector(menuClicked))
        let controls = makeGlassControls([favCircle, menuCircle])   // one shared glass sampling pass
        root.addSubview(controls)

        nameLabel.font = .skelf(16, .bold)
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.allowsExpansionToolTips = true        // a cut name shows whole under the pointer
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        let words = NSView()
        words.addSubview(nameLabel)

        copyButton.isBordered = false
        copyButton.wantsLayer = true
        copyButton.layer?.cornerRadius = 17
        copyButton.layer?.backgroundColor = NSColor.white.cgColor
        copyButton.bezelStyle = .regularSquare
        copyButton.layerContentsRedrawPolicy = .onSetNeedsDisplay      // wider or narrower, its word stays as it is
        copyButton.layerContentsPlacement = .center
        copyButton.imagePosition = .imageLeading
        copyButton.imageHugsTitle = true
        copyButton.target = self
        copyButton.action = #selector(copyClicked)
        copyButton.translatesAutoresizingMaskIntoConstraints = false   // hover/press/spring-back come from AnimatedButton defaults
        setCopyTitle("Copy")
        words.addSubview(copyButton)
        let pane = GlassPane(words)
        root.addSubview(pane)
        art.onPicture = { [weak self, weak pane] in
            guard let self, let pane else { return }
            self.matchPicture(pane, [self.favCircle, self.menuCircle], [(self.nameLabel, 1)])
            self.copyButton.layer?.backgroundColor = GlassPane.ink(self.art.lightAtFoot).cgColor
            self.setCopyTitle(self.copyTitle)
        }

        NSLayoutConstraint.activate([
            art.topAnchor.constraint(equalTo: root.topAnchor),
            art.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            art.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            art.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            controls.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            controls.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),

            pane.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: GlassPane.margin),
            pane.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -GlassPane.margin),
            pane.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -GlassPane.margin),

            nameLabel.topAnchor.constraint(equalTo: words.topAnchor, constant: 10),
            nameLabel.leadingAnchor.constraint(equalTo: words.leadingAnchor, constant: 12),
            nameLabel.trailingAnchor.constraint(equalTo: words.trailingAnchor, constant: -12),

            copyButton.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 9),
            copyButton.leadingAnchor.constraint(equalTo: words.leadingAnchor, constant: 8),
            copyButton.trailingAnchor.constraint(equalTo: words.trailingAnchor, constant: -8),
            copyButton.bottomAnchor.constraint(equalTo: words.bottomAnchor, constant: -8),
            copyButton.heightAnchor.constraint(equalToConstant: 34)
        ])
        nameLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        card.addTrackingArea(NSTrackingArea(rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil))
        view = card
    }

    private var copyTitle = "Copy"
    private func setCopyTitle(_ s: String) {
        copyTitle = s
        copyButton.image = s == "Copied" ? Icon.done.image(13) : nil
        copyButton.contentTintColor = GlassPane.ink(!art.lightAtFoot)
        copyButton.attributedTitle = NSAttributedString(string: copyButton.image == nil ? s : " " + s,
            attributes: [.foregroundColor: GlassPane.ink(!art.lightAtFoot), .font: NSFont.skelf(14, .bold)])
    }

    func configure(_ skill: Skill, isFavorite: Bool) {
        skillId = skill.id
        self.skill = skill
        artKey = skill.id
        // Each skill card wears its own unique art: the mapped Creative-Commons image when
        // available, otherwise an immediate generated themed fallback (gradient + icon).
        if let picture = ArtStore.shared.picture(skill.id) {
            art.setPicture(picture)
        } else {
            let here = ArtStore.shared.isHere(skill.id)
            if here { art.clear() } else { art.setThemedFallback(skill) }
            let key = skill.id
            ArtStore.shared.fetch(skill) { [weak self] picture in
                guard let self, self.artKey == key else { return }
                if let picture { self.art.setPicture(picture, here ? .soft : .asNew) } else if here { self.art.setThemedFallback(skill) }
            }
        }
        nameLabel.stringValue = skill.name
        setFavorite(isFavorite, animated: false)
        setCopyTitle("Copy")
        view.alphaValue = skill.enabled ? 1.0 : 0.62
        // The slash command is no longer in a system tooltip; expose it to VoiceOver on the
        // button that copies it (name + description stay readable as the visible labels).
        copyButton.setAccessibilityHelp("Copies \(skill.initiator) to the clipboard")
        resetHover()                        // the hover info is now a Liquid Glass tip
    }

    /// Update the star, optionally with a springy pop (used when the user toggles it).
    func setFavorite(_ on: Bool, animated: Bool) {
        isFav = on
        favCircle.button.image = (on ? Icon.starFilled : .starOutline).image(13, label: on ? "Favorited" : "Favorite")
        if animated {
            springPop(favCircle.layer, from: on ? 0.5 : 0.86, damping: 9, stiffness: 380)
            if on { favoriteBurst() }
        }
    }

    @objc private func favClicked() {
        setFavorite(!isFav, animated: true)   // animate in place first…
        onToggleFavorite?()                    // …then persist (no destructive grid reload)
    }
    @objc private func menuClicked() { onMenu?(menuCircle) }
    @objc private func copyClicked() {
        onCopy?()
        // The click pop (squash + spring back) is handled by AnimatedButton.sendAction.
        setCopyTitle("Copied")
        // A brief grey wash confirms the copy, then settles back.
        if !AppSettings.shared.reduceMotion, let l = copyButton.layer {
            let flash = CABasicAnimation(keyPath: "backgroundColor")
            flash.fromValue = NSColor(white: art.lightAtFoot ? 0.45 : 0.72, alpha: 1).cgColor
            flash.toValue = l.backgroundColor
            flash.duration = 0.7
            flash.timingFunction = CAMediaTimingFunction(name: .easeOut)
            l.add(flash, forKey: "copyFlash")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in self?.setCopyTitle("Copy") }
    }

    // A quick expanding ring when a skill is favorited (secondary action / follow-through).
    private func favoriteBurst() {
        guard !AppSettings.shared.reduceMotion, let host = favCircle.layer else { return }
        let ring = CAShapeLayer()
        ring.frame = favCircle.bounds
        let r: CGFloat = 11
        ring.path = CGPath(ellipseIn: CGRect(x: favCircle.bounds.midX - r, y: favCircle.bounds.midY - r,
                                             width: r * 2, height: r * 2), transform: nil)
        ring.fillColor = NSColor.clear.cgColor
        ring.strokeColor = GlassPane.ink(art.lightAtTop).cgColor
        ring.lineWidth = 2
        host.addSublayer(ring)
        let scale = CABasicAnimation(keyPath: "transform.scale"); scale.fromValue = 0.4; scale.toValue = 1.9
        let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 0.9; fade.toValue = 0
        let g = CAAnimationGroup(); g.animations = [scale, fade]; g.duration = 0.5
        g.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ring.add(g, forKey: "burst")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { ring.removeFromSuperlayer() }
    }

    func pressPop() { springPop(view.layer, from: 0.97) }

    override func mouseEntered(with event: NSEvent) {
        hovering = true; applyHover()
        if let s = skill {
            // Warm the on-device model while browsing, and pre-generate this skill's explanation if
            // the pointer dwells — so opening the card shows it instantly instead of cold-starting.
            SkillFinder.shared.prewarm()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                guard let self = self, self.hovering, self.skill?.id == s.id else { return }
                Task { _ = await SkillFinder.shared.summary(for: s) }
            }
        }
    }
    override func mouseExited(with event: NSEvent) { hovering = false; applyHover() }
}

// MARK: - Folder tile (same card shape, gradient + folder glyph)

final class FolderGridItem: CardGridItem {
    private let nameLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private var menuCircle: GlassCircleButton!

    override func loadView() {
        let card = CardRootView(), root = card.content
        art.translatesAutoresizingMaskIntoConstraints = false
        art.layer?.cornerRadius = CardRootView.corner
        root.addSubview(art)

        menuCircle = GlassCircleButton(.more, label: "More", target: self, action: #selector(menuClicked))
        let controls = makeGlassControls([menuCircle])   // same glass treatment as skill cards
        root.addSubview(controls)

        nameLabel.font = .skelf(16, .bold)
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.allowsExpansionToolTips = true        // a cut name shows whole under the pointer
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        let words = NSView()
        words.addSubview(nameLabel)

        countLabel.font = .skelf(14, .medium)
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        words.addSubview(countLabel)
        let pane = GlassPane(words)
        root.addSubview(pane)
        art.onPicture = { [weak self, weak pane] in
            guard let self, let pane else { return }
            self.matchPicture(pane, [self.menuCircle], [(self.nameLabel, 1), (self.countLabel, 0.72)])
        }

        NSLayoutConstraint.activate([
            art.topAnchor.constraint(equalTo: root.topAnchor),
            art.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            art.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            art.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            controls.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            controls.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),

            pane.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: GlassPane.margin),
            pane.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -GlassPane.margin),
            pane.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -GlassPane.margin),

            nameLabel.topAnchor.constraint(equalTo: words.topAnchor, constant: 11),
            nameLabel.leadingAnchor.constraint(equalTo: words.leadingAnchor, constant: 12),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: countLabel.leadingAnchor, constant: -8),
            nameLabel.bottomAnchor.constraint(equalTo: words.bottomAnchor, constant: -11),
            countLabel.firstBaselineAnchor.constraint(equalTo: nameLabel.firstBaselineAnchor),
            countLabel.trailingAnchor.constraint(equalTo: words.trailingAnchor, constant: -12)
        ])
        card.addTrackingArea(NSTrackingArea(rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil))
        view = card
    }

    // The special "Favorites" folder — distinct art, no ⋯ menu.
    func configureFavorites(_ skills: [Skill]) {
        artKey = "__favorites__"
        showFavorites(Array(skills.sorted { $0.id < $1.id }.prefix(8)))
        nameLabel.stringValue = "Favorites"
        setCount(skills: skills.count)
        menuCircle.isHidden = true
        resetHover()
    }

    /// The brightest, most colorful picture among the favorites goes behind the star.
    private func showFavorites(_ skills: [Skill]) {
        gather(skills, "__favorites__") { [weak self] pictures in
            self?.art.setFavoritesArt(pictures.values.max { SkillArtView.glow(of: $0) < SkillArtView.glow(of: $1) })
            guard pictures.isEmpty, let first = skills.first, !ArtStore.shared.isHere(first.id) else { return }
            ArtStore.shared.fetch(first) { picture in
                if picture != nil, self?.artKey == "__favorites__" { self?.showFavorites(skills) }
            }
        }
    }

    /// The pictures of `skills` that are on this Mac, by skill, once they can all be drawn and if the
    /// card still shows `key` by then. At once when they already can be.
    private func gather(_ skills: [Skill], _ key: String, then: @escaping ([String: CGImage]) -> Void) {
        let here = skills.filter { ArtStore.shared.isHere($0.id) }
        var left = here.count, pictures: [String: CGImage] = [:]
        guard left > 0 else { return then([:]) }
        if here.contains(where: { ArtStore.shared.picture($0.id) == nil }) { art.clear() }
        for skill in here {
            ArtStore.shared.fetch(skill) { [weak self] picture in
                pictures[skill.id] = picture
                left -= 1
                if left == 0, self?.artKey == key { then(pictures) }
            }
        }
    }

    func configure(_ node: FolderStore.Node, inMenuBar: Bool, mosaicSkills: [Skill] = []) {
        menuCircle.isHidden = false
        // creator folders wear the creator's avatar; custom folders show a 2×2 mosaic of
        // their skills' paintings (album-cover style); empty folders fall back to a gradient.
        if let creator = node.creatorLogin {
            artKey = creator
            if let img = AvatarStore.shared.cached(creator) { art.setCreator(creator, img) } else {
                art.setGradient(node.name)
                let key = creator
                AvatarStore.shared.fetch(creator) { [weak self] img in
                    guard let self = self, self.artKey == key, let img = img else { return }
                    self.art.setCreator(creator, img)
                }
            }
        } else if node.autoCreator == nil, !mosaicSkills.isEmpty {
            artKey = "mosaic:" + node.id
            rebuildMosaic(node: node, skills: Array(mosaicSkills.prefix(4)))
        } else {
            artKey = "grad:" + node.name
            art.setGradient(node.name)
        }
        nameLabel.stringValue = node.name
        setCount(skills: node.skills.count, folders: node.folders.count)
        resetHover()
    }
    /// How many things are inside, as a number: VoiceOver says of what.
    private func setCount(skills: Int, folders: Int = 0) {
        countLabel.stringValue = (skills + folders).formatted()
        countLabel.setAccessibilityLabel(whatIsInside(skills: skills, folders: folders))
    }

    // Compose the folder's mosaic from its skills' art (cached painting, else themed art),
    // then fetch any missing paintings and recompose when they land.
    private func rebuildMosaic(node: FolderStore.Node, skills: [Skill]) {
        let key = "mosaic:" + node.id
        gather(skills, key) { [weak self] pictures in
            self?.art.setMosaic(SkillArtView.mosaicImage(skills.map { pictures[$0.id] ?? SkillArtView.themedImage($0) }, seed: node.name))
            for skill in skills where !ArtStore.shared.isHere(skill.id) {
                ArtStore.shared.fetch(skill) { picture in
                    guard let self, picture != nil, self.artKey == key else { return }
                    self.rebuildMosaic(node: node, skills: skills)
                }
            }
        }
    }

    @objc private func menuClicked() { onMenu?(menuCircle) }
    func pressPop() { springPop(view.layer, from: 0.97) }

    override func mouseEntered(with event: NSEvent) { hovering = true; applyHover() }
    override func mouseExited(with event: NSEvent) { hovering = false; applyHover() }
}

// MARK: - Detail screen

// Semantic-font helpers (respect the system text-size ramp instead of magic numbers).
