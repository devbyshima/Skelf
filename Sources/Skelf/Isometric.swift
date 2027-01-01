// The moving isometric pictures of the empty states: Skelf's own window, its cards and its search.
// What they look like is worked out in Resources/iso.js, as one row of numbers per moment; here
// it's painted, with the small pictures in Resources/Empty on the cards.

import JavaScriptCore
import SwiftUI
import os

/// What an empty place shows. The raw values are the names in iso.js.
enum EmptyScene: String {
    case noSkills = "none"
    case folder
    case favorites = "star"
    case noResults = "lost"
    case searching = "wait"

    /// The heights between which the picture is drawn, over its whole round (`reach` in iso.js).
    /// What is empty above and below is left out, so that picture and words stand in the middle
    /// together.
    var reach: ClosedRange<CGFloat> {
        switch self {
        case .noSkills: 67...263
        case .folder: 68...263
        case .favorites: 62...271
        case .noResults: 46...263
        case .searching: 49...263
        }
    }
}

/// A skill's card as a flat picture, for the drawn cards of the empty states and the onboarding.
@MainActor
enum CardFace {
    /// The made up skills whose pictures are in the app.
    static let names = ["write", "design", "plan", "review", "ship", "debug"]

    /// A picture from Resources/Empty.
    static func bundled(_ name: String) -> CGImage? {
        skelfResourceBundle.url(forResource: name, withExtension: "webp", subdirectory: "Empty")
            .flatMap(NSImage.init(contentsOf:))?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    private static let blur = CIContext()

    /// As a card looks in the app: its picture, and the command and Copy on a pane of glass.
    static func drawing(_ name: String, _ picture: CGImage, scale: CGFloat = 1.5) -> CGImage? {
        let size = CGSize(width: 384, height: 512), all = CGRect(origin: .zero, size: size)
        let pixels = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
        let plain = Solid.draw(size.width, size.height, scale) { Solid.fill(picture, in: all, corner: 0, of: $0) }
        guard let plain else { return nil }
        let blurred = CIImage(cgImage: plain).clampedToExtent().applyingGaussianBlur(sigma: 16 * scale).cropped(to: pixels)
        let soft = blur.createCGImage(blurred, from: pixels)
        return Solid.draw(size.width, size.height, scale) { context in
            context.draw(plain, in: all)
            let pane = CGRect(x: 17, y: 17, width: 350, height: 150)
            let edge = CGPath(roundedRect: pane, cornerWidth: 34, cornerHeight: 34, transform: nil)
            context.saveGState()
            context.addPath(edge)
            context.clip()
            if let soft { context.draw(soft, in: all) }
            context.setFillColor(CGColor(gray: 0, alpha: 0.28))
            context.fill(pane)
            context.restoreGState()
            context.addPath(edge)
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.28))
            context.setLineWidth(2)
            context.strokePath()
            Solid.text(name, .skelf(38, .bold), .white, at: CGPoint(x: 39, y: 126), width: 306)
            let button = CGRect(x: 33, y: 33, width: 318, height: 58)
            context.addPath(CGPath(roundedRect: button, cornerWidth: 29, cornerHeight: 29, transform: nil))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fillPath()
            Solid.text("Copy", .skelf(27, .semibold), NSColor(white: 0.09, alpha: 1), at: CGPoint(x: 192, y: 62), centered: true)
        }
    }
}

/// Runs iso.js, away from the main thread.
private actor Scenery {
    static let shared = Scenery()
    /// How large the space is that a picture is drawn in, in points.
    static let room = CGSize(width: 320, height: 250)

    private lazy var script: JSContext? = {
        let log = Logger(subsystem: "dev.fulltime.skelf", category: "pictures")
        guard let file = skelfResourceBundle.url(forResource: "iso", withExtension: "js"),
              let code = try? String(contentsOf: file, encoding: .utf8), let context = JSContext() else {
            log.error("The pictures of the empty states are not in the app.")
            return nil
        }
        context.exceptionHandler = { _, error in log.error("A picture: \(error?.toString() ?? "?", privacy: .public)") }
        context.evaluateScript(code, withSourceURL: file)
        return context
    }()
    private lazy var picture = script?.evaluateScript("picture")

    /// What can lie on a card or a thing, in the order of PICS in iso.js.
    @MainActor static let pictures: [Image] = {
        let cards = CardFace.names.map { name in CardFace.bundled(name).flatMap { CardFace.drawing(name, $0, scale: 0.5) } }
        let marks = ["mark-white", "mark-black"].map(CardFace.bundled)
        return (cards + marks).map { $0.map { Image(decorative: $0, scale: 1) } ?? Image(nsImage: NSImage()) }
    }()

    /// One moment of a picture. Less than nothing is the moment that stands still.
    func moment(_ scene: EmptyScene, _ time: Double, dark: Bool) -> [Int32] {
        guard let made = picture?.call(withArguments: [scene.rawValue, time, dark]),
              let context = made.context?.jsGlobalContextRef,
              let object = JSValueToObject(context, made.jsValueRef, nil),
              let bytes = JSObjectGetTypedArrayBytesPtr(context, object, nil) else { return [] }
        let count = JSObjectGetTypedArrayLength(context, object, nil)
        return Array(UnsafeBufferPointer(start: bytes.assumingMemoryBound(to: Int32.self), count: count))
    }
}

/// The picture of an empty place. It moves only while it can be seen, and stands still for whoever
/// asked for less motion, in Skelf's settings or the system's.
struct Isometric: View {
    let scene: EmptyScene
    var width: CGFloat = 270
    @State private var moment: [Int32] = []
    @State private var start = Date()
    @State private var busy = false
    @State private var seen = true
    @Environment(\.colorScheme) private var look
    @Environment(\.accessibilityReduceMotion) private var systemCalm

    private var calm: Bool { systemCalm || AppSettings.shared.reduceMotion }

    var body: some View {
        let scale = width / Scenery.room.width, reach = scene.reach
        Canvas { canvas, _ in
            canvas.translateBy(x: 0, y: -reach.lowerBound * scale)
            Self.paint(&canvas, moment, scale / 10, Scenery.pictures.map { canvas.resolve($0) })
        }
        .frame(width: width, height: (reach.upperBound - reach.lowerBound) * scale)
        // The clock stands behind the picture, or it would be painted twice: once when the time
        // comes and once when the moment is there.
        .background {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: calm || !seen)) { clock in
                Color.clear.onChange(of: clock.date, initial: true) { ask(clock.date) }
            }
        }
        .background(Sight(seen: $seen))
        .onChange(of: look) { ask(.now) }
        .task(id: scene) {
            start = .now
            ask(.now)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func ask(_ now: Date) {
        guard !busy else { return }
        busy = true
        let time = calm ? -1 : max(0, now.timeIntervalSince(start)), dark = look == .dark
        Task {
            let made = await Scenery.shared.moment(scene, time, dark: dark)
            if !made.isEmpty { moment = made }
            busy = false
        }
    }

    /// Paints a row of numbers as `shapes` in iso.js tells it, from the back to the front.
    /// `unit`: how many points a tenth of a point of the picture is.
    private static func paint(_ canvas: inout GraphicsContext, _ list: [Int32], _ unit: CGFloat,
                              _ pictures: [GraphicsContext.ResolvedImage]) {
        var i = 0
        func next() -> Int32 {
            defer { i += 1 }
            return list[i]
        }
        func spot() -> CGPoint {
            defer { i += 2 }
            return CGPoint(x: CGFloat(list[i]) * unit, y: CGFloat(list[i + 1]) * unit)
        }
        func line(closed: Bool) -> Path {
            let count = Int(next())
            return Path { path in
                for j in 0..<count { if j == 0 { path.move(to: spot()) } else { path.addLine(to: spot()) } }
                if closed { path.closeSubpath() }
            }
        }
        while i < list.count {
            let kind = next()
            canvas.opacity = Double(next()) / 100
            let what = next(), shade = GraphicsContext.Shading.color(Color(.sRGB, white: Double(what) / 255))
            switch kind {
            case 1:
                let seam = next() == 1, shape = line(closed: true)
                canvas.fill(shape, with: shade)
                if seam { canvas.stroke(shape, with: shade, style: StrokeStyle(lineWidth: 7 * unit, lineJoin: .round)) }
            case 2:
                let width = CGFloat(next()) * unit, count = Int(next())
                let lines = Path { path in
                    for _ in 0..<count {
                        path.move(to: spot())
                        path.addLine(to: spot())
                    }
                }
                canvas.stroke(lines, with: shade, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            case 4:
                let across = spot(), down = spot(), corner = spot(), place = line(closed: true)
                guard pictures.indices.contains(Int(what)) else { continue }
                canvas.drawLayer { layer in
                    layer.clip(to: place)
                    layer.concatenate(CGAffineTransform(a: across.x / 100, b: across.y / 100, c: down.x / 100, d: down.y / 100, tx: corner.x, ty: corner.y))
                    layer.draw(pictures[Int(what)], in: CGRect(x: 0, y: 0, width: 100, height: 100))
                }
            default:
                let width = CGFloat(next()) * unit, dash = CGFloat(next()) * unit, closed = next() == 1
                let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash > 0 ? [dash, dash] : [])
                canvas.stroke(line(closed: closed), with: shade, style: style)
            }
        }
    }
}

/// Tells whether the window a view is in can be seen. A closed menu keeps its views, and a window can
/// be covered or in the Dock: a picture that moves there only uses up the battery.
private struct Sight: NSViewRepresentable {
    @Binding var seen: Bool

    func makeNSView(context: Context) -> Eye { Eye { seen = $0 } }
    func updateNSView(_ view: Eye, context: Context) {}

    final class Eye: NSView {
        private let tell: (Bool) -> Void

        init(tell: @escaping (Bool) -> Void) {
            self.tell = tell
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(look),
                                                   name: NSWindow.didChangeOcclusionStateNotification, object: window)
            look()
        }

        @objc private func look() {
            // Not while SwiftUI is still putting the view in place.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.tell(self.window?.occlusionState.contains(.visible) ?? false)
            }
        }
    }
}
