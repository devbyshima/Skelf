// Skelf's icons. Every one is from Keyline Icons (keylineicons.com, MIT) in its two-tone
// style (the drawing over a lighter fill), the set StarHash draws its icons from. The raw values are Keyline's own names.
//
// scripts/make-ui-icons.swift turns Keyline's SVGs (scripts/keyline-icons) into the vector PDFs in
// Resources/Icons. To add an icon, put its SVG there, run the script and give it a case here.

import AppKit
import SwiftUI

enum Icon: String, CaseIterable {
    // Controls
    case star, more = "more-horizontal", search, close = "circle-x", cross = "x", back = "chevron-left", next = "chevron-right"
    case copy, paste = "clipboard-paste", done = "circle-check", bin, folder, window = "app-window"
    case alert = "triangle-alert", external = "square-arrow-up-right"
    /// A skill's star, empty until it is given and full after: two tones would look half given.
    case starOutline = "star-outline", starFilled = "star-filled"
    // What a release did
    case added = "circle-plus", removed = "circle-minus"
    // Settings
    case gear = "settings", brush = "paintbrush", sparkles, update = "circle-arrow-down"
    case login = "log-in", menuBar = "panel-top", keyboard, volume, theme = "sun-moon", picture = "image"
    case refresh = "refresh-cw", clock, beta = "flask-conical"
    // On the art drawn for a skill without a picture
    case play = "circle-play", wind, sound = "audio-lines", grid = "grid-2x2", layers, layersDashed = "layers-dashed"
    case seal = "badge-check", bug, stethoscope, wand = "wand-sparkles", columns = "landmark", layout = "layout-dashboard"
    case scribble, box, language, document = "file-text", newspaper, pen = "pen-line", inbox
    case inboxDown = "inbox-arrow-down", swap = "arrow-left-right", branch = "git-branch", merge = "git-merge"
    case checklist = "list-checks", signpost, map, graduation = "graduation-cap", flame, chat = "messages-square"
    case notebook, lock, megaphone, user, walk = "person-walking", shieldCheck = "shield-check", shield, package
    case numbers = "list-ordered", puzzle, shapes, timer, dumbbell, hammer
    case bolt = "zap", hourglass, archive

    /// The side of the square an icon is drawn in, to look as large as words of `points`.
    static func side(_ points: CGFloat) -> CGFloat { (points * 1.2).rounded() }

    private static var loaded: [Icon: NSImage] = [:]

    /// The drawing, to be colored by whatever shows it.
    func image(_ points: CGFloat = 13, label: String? = nil) -> NSImage {
        let drawing = Self.loaded[self] ?? {
            let file = skelfResourceBundle.url(forResource: rawValue, withExtension: "pdf", subdirectory: "Icons")
            let image = file.flatMap(NSImage.init(contentsOf:)) ?? NSImage(size: NSSize(width: 24, height: 24))
            Self.loaded[self] = image
            return image
        }()
        let image = (drawing.copy() as? NSImage) ?? drawing
        let side = Self.side(points)
        image.size = NSSize(width: side, height: side)
        image.isTemplate = true
        image.accessibilityDescription = label
        return image
    }

    /// Draws the icon in one color, around `center`.
    func draw(at center: NSPoint, side: CGFloat, color: NSColor) {
        let box = NSRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
        let drawing = image()
        NSImage(size: box.size, flipped: false) { rect in
            drawing.draw(in: rect)
            color.withAlphaComponent(1).set()
            rect.fill(using: .sourceIn)
            return true
        }.draw(in: box, from: .zero, operation: .sourceOver, fraction: color.alphaComponent)
    }
}

extension Image {
    init(icon: Icon, _ points: CGFloat = 13) { self.init(nsImage: icon.image(points)) }
}
