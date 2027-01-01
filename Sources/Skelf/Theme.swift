// The app's colors: black, white and the greys between them, the same neutrals as StarHash.
//
// Light mode is a white page with #F5F6F5 for what is filled and #E1E1E1 around what is outlined,
// words in #171717 and #707070. Dark mode is a #101010 page with #262626 fills and #333333
// outlines, words in #FAFBFA and #A3A3A3. The accent is the text color itself, with the page's
// color on it. The pictures (covers and avatars) keep their own colors; nothing else has one, apart
// from the system's red on a delete button.

import AppKit
import SwiftUI

enum Theme {
    /// The window behind everything.
    static let page = NSColor(light: 0xFFFFFF, dark: 0x101010)
    /// What is filled on the page: a callout, a file's header.
    static let card = NSColor(light: 0xF5F6F5, dark: 0x262626)
    /// A control or an icon's tile on a card.
    static let raised = NSColor(light: 0xEBECEB, dark: 0x333333)
    /// The line around an outlined card.
    static let outline = NSColor(light: 0xE1E1E1, dark: 0x333333)
    /// The hairline inside a picture's edge, over whatever the picture is.
    static let edge = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 1, alpha: 0.14) : NSColor(white: 0, alpha: 0.12)
    }

    static let ink = NSColor(light: 0x171717, dark: 0xFAFBFA)
    static let quiet = NSColor(light: 0x707070, dark: 0xA3A3A3)
    static let muted = NSColor(light: 0x8A8A8A, dark: 0x808080)

    /// The main button, and what is written on it.
    static let fill = ink
    static let onFill = NSColor(light: 0xFFFFFF, dark: 0x101010)

    /// Controls the system draws itself (a checkbox, a focus ring, a selected tab) take the accent
    /// chosen in System Settings, which could be any color. In this app they take `AccentColor`
    /// from the asset catalog instead: -2 is no accent the system knows, so it falls back to the
    /// app's own. The value lives in memory only and nothing is written to the preferences.
    /// Call it before `NSApplication` is made.
    static func useOwnAccent() {
        let defaults = UserDefaults.standard
        var domain = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        domain["AppleAccentColor"] = -2
        defaults.setVolatileDomain(domain, forName: UserDefaults.argumentDomain)
    }
}

extension NSColor {
    /// A color that follows the appearance, from two `0xRRGGBB` values.
    convenience init(light: Int, dark: Int) {
        self.init(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
                           green: CGFloat(hex >> 8 & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
    }
}

/// Text is set in Space Grotesk, StarHash's typeface: medium unless it says otherwise, buttons
/// semibold, titles bold. The system's monospaced font stays for commands and code.
extension NSFont {
    /// Registers the typeface on first use.
    private static let hasTypeface: Bool = {
        guard let file = skelfResourceBundle.url(forResource: "SpaceGrotesk", withExtension: "ttf", subdirectory: "Fonts") else { return false }
        return CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
    }()

    static func skelf(_ size: CGFloat, _ weight: NSFont.Weight = .medium) -> NSFont {
        let system = NSFont.systemFont(ofSize: size, weight: weight)
        guard hasTypeface else { return system }
        let traits = [NSFontDescriptor.TraitKey.weight: weight.rawValue]
        return NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: "Space Grotesk", .traits: traits]), size: size) ?? system
    }
}

extension Font {
    static func skelf(_ size: CGFloat, _ weight: NSFont.Weight = .medium) -> Font { Font(NSFont.skelf(size, weight)) }
}

/// A plain area of one color, which follows the appearance.
final class ColorView: NSView {
    private let color: NSColor
    init(_ color: NSColor) { self.color = color; super.init(frame: .zero); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError() }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = color.cgColor }
}

extension Color {
    static let page = Color(nsColor: Theme.page)
    static let card = Color(nsColor: Theme.card)
    static let outline = Color(nsColor: Theme.outline)
    static let ink = Color(nsColor: Theme.ink)
    static let quiet = Color(nsColor: Theme.quiet)
    static let onFill = Color(nsColor: Theme.onFill)
}

/// A window's buttons: the main one is the text color, lit from above, with the page's color on it;
/// the one beside it is a grey fill. They are equally high, and with a `width` equally wide.
struct MainButtonStyle: ButtonStyle {
    var width: CGFloat?
    var height: CGFloat = 30
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.skelf(height > 36 ? 15 : 13, .semibold))
            .foregroundStyle(Color.onFill)
            .padding(.horizontal, width == nil ? 16 : 8)
            .frame(width: width, height: height)
            .background(Color.ink, in: .capsule)
            .overlay(Capsule().fill(LinearGradient(colors: [.white.opacity(0.16), .clear], startPoint: .top, endPoint: .bottom)))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(.capsule)
    }
}

extension Animation {
    /// How glass moves: it flows to where it goes and gives a little when it gets there. Nil for
    /// whoever asked for less motion, in Skelf's settings or the system's.
    static var flow: Animation? {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || AppSettings.shared.reduceMotion
            ? nil : .spring(duration: 0.45, bounce: 0.26)
    }
}

struct QuietButtonStyle: ButtonStyle {
    var width: CGFloat?
    var height: CGFloat = 30
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.skelf(13))
            .foregroundStyle(Color.ink.opacity(isEnabled ? 1 : 0.4))
            .padding(.horizontal, width == nil ? 16 : 8)
            .frame(width: width, height: height)
            .background(Color.ink.opacity(0.09), in: .capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.capsule)
    }
}
