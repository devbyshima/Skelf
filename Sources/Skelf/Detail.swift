// The two-column skill detail view (banner + SKILL.md + sticky sidebar) and menu helpers.

import AppKit
import SwiftUI
import Observation
import QuartzCore
import CoreServices
import ServiceManagement
import Carbon.HIToolbox

// What stands on the banner is there to be read. A click on it is for the picture behind it.
private final class ShowGlass: NSGlassEffectView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
private final class ShowLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class SkillDetailView: NSView {
    var onCopy: ((Skill) -> Void)?
    private var skill: Skill?
    private var artToken = 0

    private let banner = RippleBannerView()
    private var bannerLight = false { didSet { matchTitlebar() } }
    private let bannerName = ShowLabel(labelWithString: "")
    private let bannerStatus = ShowLabel(labelWithString: "")
    private let bannerGlass = ShowGlass()

    private let insight = InsightCard()
    private let bodyText = RagTextView()   // SKILL.md body — scrolls internally for big files
    private let sidebarStack = NSStackView()
    private weak var leftColumn: NSView?   // left content column + sidebar — for the open cascade
    private weak var sideColumn: NSView?
    private var lastAnimatedId = ""

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        build()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func build() {
        banner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(banner)
        banner.toolTip = "Click to view the full image"
        banner.onPicture = { [weak self] light in
            self?.bannerLight = light.top
            self?.matchBanner(light.foot)
        }
        banner.onClick = { [weak self] in self?.bannerClicked() }   // ripple plays first (in the banner)
        bannerGlass.style = .clear
        bannerGlass.cornerRadius = 16
        bannerGlass.translatesAutoresizingMaskIntoConstraints = false
        banner.addSubview(bannerGlass)
        bannerName.font = .skelf(24, .bold)
        bannerName.lineBreakMode = .byTruncatingTail
        // Strong enough to hold the glass open, too weak to keep the window from getting narrower.
        bannerName.setContentCompressionResistancePriority(.init(490), for: .horizontal)
        bannerStatus.font = .skelf(15, .medium)
        bannerStatus.setContentHuggingPriority(.required, for: .horizontal)
        for label in [bannerName, bannerStatus] {
            label.translatesAutoresizingMaskIntoConstraints = false
            banner.addSubview(label)
        }

        let bodyRow = NSView()
        bodyRow.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bodyRow)

        // left: the SKILL.md in a card, in its OWN scrolling NSTextView — viewport layout keeps a big
        // one (e.g. humanizer's 34KB) fast to open and smooth to scroll (a single giant NSTextField
        // laid the whole thing out up front, which was the open-lag and scroll-jank).
        let leftBox = NSView()
        leftBox.translatesAutoresizingMaskIntoConstraints = false
        bodyRow.addSubview(leftBox)
        leftColumn = leftBox

        // The SKILL.md in a bordered card, in a scroll view of its own.
        let readmeCard = NSView()
        readmeCard.wantsLayer = true
        readmeCard.layer?.cornerRadius = 16
        readmeCard.layer?.borderWidth = 1
        reactiveBorder(readmeCard) { Theme.outline }
        reactiveBackground(readmeCard) { Theme.page }
        readmeCard.layer?.masksToBounds = true
        readmeCard.translatesAutoresizingMaskIntoConstraints = false
        leftBox.addSubview(readmeCard)
        // the rendered SKILL.md, in its own scroll view (NSTextView document = lazy layout)
        let bodyScroll = NSScrollView()
        bodyScroll.translatesAutoresizingMaskIntoConstraints = false
        bodyScroll.hasVerticalScroller = true
        bodyScroll.autohidesScrollers = true
        bodyScroll.scrollerStyle = .overlay
        bodyScroll.drawsBackground = false
        bodyScroll.borderType = .noBorder
        readmeCard.addSubview(bodyScroll)
        bodyText.textContainer?.replaceLayoutManager(CodeLayout())
        bodyText.isEditable = false
        bodyText.isSelectable = true
        bodyText.drawsBackground = false
        bodyText.textContainerInset = NSSize(width: 18, height: 18)
        bodyText.minSize = NSSize(width: 0, height: 0)
        bodyText.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        bodyText.isVerticallyResizable = true
        bodyText.isHorizontallyResizable = false
        bodyText.autoresizingMask = [.width]
        bodyText.textContainer?.widthTracksTextView = true
        bodyText.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        bodyText.layoutManager?.allowsNonContiguousLayout = true
        bodyText.linkTextAttributes = [.foregroundColor: Theme.ink,
                                       .underlineStyle: NSUnderlineStyle.single.rawValue]
        bodyScroll.documentView = bodyText

        NSLayoutConstraint.activate([
            readmeCard.topAnchor.constraint(equalTo: leftBox.topAnchor, constant: 20),
            readmeCard.leadingAnchor.constraint(equalTo: leftBox.leadingAnchor, constant: 24),
            readmeCard.trailingAnchor.constraint(equalTo: leftBox.trailingAnchor, constant: -22),
            readmeCard.bottomAnchor.constraint(equalTo: leftBox.bottomAnchor, constant: -20),   // fills + resizes with the window

            bodyScroll.topAnchor.constraint(equalTo: readmeCard.topAnchor),
            bodyScroll.leadingAnchor.constraint(equalTo: readmeCard.leadingAnchor),
            bodyScroll.trailingAnchor.constraint(equalTo: readmeCard.trailingAnchor),
            bodyScroll.bottomAnchor.constraint(equalTo: readmeCard.bottomAnchor)
        ])

        // right: sticky sidebar (own scroll)
        let sidebarScroll = NSScrollView()
        sidebarScroll.translatesAutoresizingMaskIntoConstraints = false
        sidebarScroll.hasVerticalScroller = true
        sidebarScroll.autohidesScrollers = true
        sidebarScroll.scrollerStyle = .overlay
        sidebarScroll.drawsBackground = false
        sidebarScroll.borderType = .noBorder
        bodyRow.addSubview(sidebarScroll)
        sideColumn = sidebarScroll
        let sideClip = sidebarScroll.contentView
        let sideDoc = FlippedView()
        sideDoc.translatesAutoresizingMaskIntoConstraints = false
        sidebarScroll.documentView = sideDoc
        sidebarStack.orientation = .vertical
        sidebarStack.alignment = .leading
        sidebarStack.spacing = 14
        sidebarStack.translatesAutoresizingMaskIntoConstraints = false
        sideDoc.addSubview(sidebarStack)

        NSLayoutConstraint.activate([
            banner.topAnchor.constraint(equalTo: topAnchor),   // fill to the very top
            banner.leadingAnchor.constraint(equalTo: leadingAnchor),
            banner.trailingAnchor.constraint(equalTo: trailingAnchor),
            bannerHeight,
            bannerGlass.leadingAnchor.constraint(equalTo: banner.leadingAnchor, constant: Self.margin),   // over the cards' edge
            bannerGlass.bottomAnchor.constraint(equalTo: banner.bottomAnchor, constant: -22),
            bannerGlass.trailingAnchor.constraint(lessThanOrEqualTo: banner.trailingAnchor, constant: -Self.margin),
            bannerName.leadingAnchor.constraint(equalTo: bannerGlass.leadingAnchor, constant: 16),
            bannerName.topAnchor.constraint(equalTo: bannerGlass.topAnchor, constant: 10),
            bannerName.bottomAnchor.constraint(equalTo: bannerGlass.bottomAnchor, constant: -10),
            statusLeading,
            bannerStatus.firstBaselineAnchor.constraint(equalTo: bannerName.firstBaselineAnchor),
            bannerStatus.trailingAnchor.constraint(equalTo: bannerGlass.trailingAnchor, constant: -16),

            bodyRow.topAnchor.constraint(equalTo: banner.bottomAnchor),
            bodyRow.leadingAnchor.constraint(equalTo: leadingAnchor),
            bodyRow.trailingAnchor.constraint(equalTo: trailingAnchor),
            bodyRow.bottomAnchor.constraint(equalTo: bottomAnchor),

            leftBox.topAnchor.constraint(equalTo: bodyRow.topAnchor),
            leftBox.leadingAnchor.constraint(equalTo: bodyRow.leadingAnchor),
            leftBox.bottomAnchor.constraint(equalTo: bodyRow.bottomAnchor),
            leftBox.trailingAnchor.constraint(equalTo: sidebarScroll.leadingAnchor),

            sidebarScroll.topAnchor.constraint(equalTo: readmeCard.topAnchor),   // level with the SKILL.md
            sidebarScroll.bottomAnchor.constraint(equalTo: bodyRow.bottomAnchor),
            sidebarScroll.trailingAnchor.constraint(equalTo: bodyRow.trailingAnchor),
            sidebarScroll.widthAnchor.constraint(equalToConstant: 300),
            sideDoc.topAnchor.constraint(equalTo: sideClip.topAnchor),
            sideDoc.leadingAnchor.constraint(equalTo: sideClip.leadingAnchor),
            sideDoc.trailingAnchor.constraint(equalTo: sideClip.trailingAnchor),
            sideDoc.widthAnchor.constraint(equalTo: sideClip.widthAnchor),
            sidebarStack.topAnchor.constraint(equalTo: sideDoc.topAnchor),
            sidebarStack.leadingAnchor.constraint(equalTo: sideDoc.leadingAnchor, constant: 4),
            sidebarStack.trailingAnchor.constraint(equalTo: sideDoc.trailingAnchor, constant: -20),
            sidebarStack.bottomAnchor.constraint(lessThanOrEqualTo: sideDoc.bottomAnchor, constant: -24)
        ])
    }

    /// A third of a low window, so there is room left to read in. It follows the page's height by
    /// hand: as a constraint between the two, the window would shrink to what fits the banner.
    private lazy var bannerHeight = banner.heightAnchor.constraint(equalToConstant: 230)
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        bannerHeight.constant = min(230, (size.height * 0.33).rounded())
    }

    // CALayer colors are fixed CGColors that don't follow appearance changes, and
    // `withAlphaComponent` drops a dynamic NSColor's appearance-awareness — so re-resolve both
    // whenever the effective appearance flips (light ↔ dark).
    private var dynamicColorUpdates: [() -> Void] = []
    private func reactiveBackground(_ view: NSView, _ provider: @escaping () -> NSColor) {
        view.wantsLayer = true
        let apply: () -> Void = { [weak view, weak self] in
            (self?.effectiveAppearance ?? NSApp.effectiveAppearance).performAsCurrentDrawingAppearance {
                view?.layer?.backgroundColor = provider().cgColor
            }
        }
        apply(); dynamicColorUpdates.append(apply)
    }
    private func reactiveBorder(_ view: NSView, _ provider: @escaping () -> NSColor) {
        let apply: () -> Void = { [weak view, weak self] in
            (self?.effectiveAppearance ?? NSApp.effectiveAppearance).performAsCurrentDrawingAppearance {
                view?.layer?.borderColor = provider().cgColor
            }
        }
        apply(); dynamicColorUpdates.append(apply)
    }
    private static let margin: CGFloat = 24
    private lazy var statusLeading = bannerStatus.leadingAnchor.constraint(equalTo: bannerName.trailingAnchor)
    /// White words, or dark ones over a picture that's light there. The glass itself stays clear, and
    /// takes its colors from what's behind it.
    private func matchBanner(_ light: Bool) {
        bannerGlass.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        for (label, alpha) in [(bannerName, 1), (bannerStatus, 0.8)] {
            label.textColor = GlassPane.ink(light).withAlphaComponent(alpha)
            label.shadow = light ? nil : legibilityShadow()
        }
    }

    private func reactiveTextColor(_ field: NSTextField, _ provider: @escaping () -> NSColor) {
        let apply: () -> Void = { [weak field] in field?.textColor = provider() }
        apply(); dynamicColorUpdates.append(apply)
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance { dynamicColorUpdates.forEach { $0() } }
    }

    private func card(_ content: NSView) -> NSView {
        let c = NSView()
        c.wantsLayer = true
        c.layer?.cornerRadius = 16; c.layer?.borderWidth = 1
        reactiveBorder(c) { Theme.outline }
        reactiveBackground(c) { Theme.page }
        c.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: c.topAnchor, constant: 14),
            content.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -14),
            content.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 14),
            content.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -14)
        ])
        return c
    }

    private func metaRow(_ key: String, _ value: String) -> NSView {
        let k = NSTextField(labelWithString: key)
        k.font = .skelf(13); k.textColor = Theme.quiet
        k.setContentCompressionResistancePriority(.required, for: .horizontal)
        let v = NSTextField(labelWithString: value)
        v.font = .skelf(13); v.textColor = Theme.ink; v.alignment = .right
        v.lineBreakMode = .byTruncatingMiddle; v.isSelectable = true
        v.allowsExpansionToolTips = true
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        v.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [k, v])
        row.orientation = .horizontal; row.alignment = .firstBaseline; row.spacing = 12
        row.distribution = .fill
        k.setContentHuggingPriority(.required, for: .horizontal)
        row.translatesAutoresizingMaskIntoConstraints = false
        return row
    }

    /// A button across the width of a card in the sidebar. Its layer fills it, not a bezel: a bezel
    /// loses its color when the window isn't in front, and the words on the main one go with it.
    private func sidebarButton(_ title: String, _ icon: Icon, _ action: Selector, main: Bool = false) -> NSButton {
        let b = AnimatedButton(frame: .zero)
        name(b, title, icon, main: main)
        b.target = self
        b.action = action
        b.imagePosition = .imageLeading
        b.imageHugsTitle = true
        b.contentTintColor = main ? Theme.onFill : Theme.ink
        b.isBordered = false
        b.layer?.cornerRadius = 16
        b.layer?.cornerCurve = .continuous
        b.translatesAutoresizingMaskIntoConstraints = false
        b.heightAnchor.constraint(equalToConstant: 32).isActive = true
        reactiveBackground(b) { main ? Theme.fill : Theme.raised }
        if main { b.keyEquivalent = "\r" }
        return b
    }

    /// The window's buttons are light or dark glass after the banner under them, whatever the app's
    /// look is, and go back to the app's look when the page is left.
    private func matchTitlebar() {
        titlebar(window)?.appearance = NSAppearance(named: bannerLight ? .aqua : .darkAqua)
    }
    private func titlebar(_ window: NSWindow?) -> NSView? { window?.standardWindowButton(.closeButton)?.superview?.superview }
    override func viewWillMove(toWindow next: NSWindow?) {
        super.viewWillMove(toWindow: next)
        if next == nil { titlebar(window)?.appearance = nil }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { matchTitlebar() }
    }

    private func name(_ b: NSButton, _ title: String, _ icon: Icon, main: Bool) {
        b.image = icon.image(12.5)
        b.attributedTitle = NSAttributedString(string: " " + title, attributes: [
            .foregroundColor: main ? Theme.onFill : Theme.ink, .font: NSFont.skelf(13, main ? .semibold : .medium)])
    }

    func configure(_ skill: Skill, isFavorite: Bool) {
        let isNewSkill = skill.id != lastAnimatedId
        lastAnimatedId = skill.id
        self.skill = skill
        artToken += 1
        let token = artToken
        // The header banner wears the skill's own art (same as its card); the Source
        // sidebar below keeps the creator avatar.
        if let img = ArtStore.shared.whole(skill.id) { banner.setAvatar(img) } else {
            banner.setThemedFallback(skill)
            ArtStore.shared.fetch(skill) { [weak self] _ in
                guard let self = self, self.artToken == token, let img = ArtStore.shared.whole(skill.id) else { return }
                self.banner.setAvatar(img)
            }
        }
        // Ripple the banner when a skill is opened (after the art is in place).
        if isNewSkill {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in self?.banner.ripple() }
        }
        bannerName.stringValue = skill.name
        bannerStatus.stringValue = skill.enabled ? "" : "Off"            // on is how skills are, so it goes unsaid
        statusLeading.constant = skill.enabled ? 0 : 10

        // left column: the GitHub-style SKILL.md. The body NSTextView lays out
        // lazily (viewport), so a cached render shows instantly; otherwise read+render OFF the
        // main thread (the navigation push stays smooth) and swap it in, caching for re-opens.
        let sid = skill.id

        // Apple Intelligence's plain words on it (Foundation Models), made once and kept in
        // SkillFinder. No card without them.
        if let known = SkillFinder.shared.knownSummary(for: skill) {
            insight.say(Self.composedExplanation(known), quick: true)
        } else if SkillFinder.shared.isAvailable, !skill.description.isEmpty {
            if isNewSkill { insight.wait() }
            Task { @MainActor [weak self] in
                let summary = await SkillFinder.shared.summary(for: skill)
                guard let self, self.skill?.id == sid else { return }   // still showing this skill
                if let summary { self.insight.say(Self.composedExplanation(summary), quick: false) } else { self.insight.leave() }
            }
        } else {
            insight.isHidden = true
        }
        if let cached = Self.mdCache[sid] {
            setBody(cached)
        } else {
            setBody(NSAttributedString(string: "Loading…",
                attributes: [.font: NSFont.skelf(13), .foregroundColor: Theme.muted]))
            let mdPath = skill.skillMDPath
            let noBody = skill.isOnDisk ? "This skill's SKILL.md has no content beyond its frontmatter."
                : (skill.description.withoutDashes + "\n\nIt's built into Claude Code, which has no SKILL.md to show.").trimmingCharacters(in: .newlines)
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let raw = (try? String(contentsOfFile: mdPath, encoding: .utf8)) ?? ""
                let body = splitFrontmatter(raw)
                let bodyTrim = withoutTitle(body.trimmingCharacters(in: .whitespacesAndNewlines))
                let attr = bodyTrim.isEmpty
                    ? NSAttributedString(string: noBody,
                                         attributes: [.font: NSFont.skelf(13), .foregroundColor: Theme.quiet])
                    : renderGitHubMarkdown(bodyTrim)
                DispatchQueue.main.async {
                    Self.mdCache[sid] = attr
                    guard let self = self, self.skill?.id == sid else { return }   // still this skill
                    self.setBody(attr)
                }
            }
        }

        rebuildSidebar(skill, isFavorite: isFavorite, token: token)
        if isNewSkill { animateContentIn() }
    }

    // A gentle staggered entrance when a skill opens: banner, then the left column, then the
    // sidebar cascade up and fade in (ease-out, ≤ 340ms; matches the grid's open transition).
    private func animateContentIn() {
        guard !AppSettings.shared.reduceMotion else { return }
        let cols: [(NSView?, TimeInterval)] = [(banner, 0), (leftColumn, 0.05), (sideColumn, 0.11)]
        for (v, delay) in cols {
            guard let l = v?.layer else { continue }
            let start = CATransform3DMakeTranslation(0, -16, 0)
            let tA = CABasicAnimation(keyPath: "transform"); tA.fromValue = start; tA.toValue = CATransform3DIdentity
            let oA = CABasicAnimation(keyPath: "opacity"); oA.fromValue = 0; oA.toValue = 1
            for a in [tA, oA] {
                a.duration = 0.34
                a.timingFunction = CAMediaTimingFunction(name: .easeOut)
                a.beginTime = CACurrentMediaTime() + delay
                a.fillMode = .backwards
            }
            l.add(tA, forKey: "openInT"); l.add(oA, forKey: "openInO")
        }
    }

    private static var mdCache: [String: NSAttributedString] = [:]
    private func setBody(_ attr: NSAttributedString) {
        bodyText.show(attr)
        bodyText.scroll(NSPoint(x: 0, y: 0))   // reset scroll to top for the new skill
    }

    // Clicking the banner → a small, FIXED-footprint floating Liquid-Glass panel that frames the
    // image at its own aspect ratio (SwiftUI `ArtworkPopupView`, with a Metal ripple shader).
    private var paintingPanel: NSPanel?
    private func bannerClicked() {
        // The banner ripple was just kicked off by the tap; let it play, then a ~½s beat, then open.
        let delay = AppSettings.shared.reduceMotion ? 0.0 : 1.12
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.openPainting() }
    }
    private func openPainting() {
        guard let skill = skill else { return }
        let img = ArtStore.shared.whole(skill.id) ?? Self.fallbackImage(skill)
        // Fixed footprint: the image's LONGEST side is `maxSide`, ratio preserved (capped to screen).
        let aspect = img.size.width > 0 ? img.size.height / img.size.width : 0.66
        let vf = (self.window?.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let maxSide: CGFloat = min(680, min(vf.width, vf.height) - 120)
        let iw = (aspect > 1 ? maxSide / aspect : maxSide).rounded()
        let ih = (aspect > 1 ? maxSide : maxSide * aspect).rounded()
        let pad: CGFloat = 5, radius: CGFloat = 16
        let w = iw + pad * 2, h = ih + pad * 2

        let host = NSHostingView(rootView: ArtworkPopupView(image: img, imageSize: CGSize(width: iw, height: ih)))
        host.frame = NSRect(x: 0, y: 0, width: w, height: h)
        host.autoresizingMask = [.width, .height]

        // The Liquid-Glass frame shows through the SwiftUI view's padding.
        let glass = NSGlassEffectView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        glass.cornerRadius = radius
        glass.contentView = host

        // A container with a shadow that follows the ROUNDED corners. (A borderless window's own
        // shadow is square, so its corners poke out past the rounded glass — the "sharp points".)
        // The panel is the card plus a margin for the shadow to spread into.
        let margin: CGFloat = 36
        let pw = w + margin * 2, ph = h + margin * 2
        let container = NSView(frame: NSRect(x: 0, y: 0, width: pw, height: ph))
        container.wantsLayer = true
        glass.frame = NSRect(x: margin, y: margin, width: w, height: h)
        let shadowLayer = CALayer()
        shadowLayer.frame = glass.frame
        shadowLayer.shadowColor = NSColor.black.cgColor
        shadowLayer.shadowOpacity = 0.5
        shadowLayer.shadowRadius = 22
        shadowLayer.shadowOffset = CGSize(width: 0, height: -10)
        shadowLayer.shadowPath = CGPath(roundedRect: CGRect(origin: .zero, size: NSSize(width: w, height: h)),
                                        cornerWidth: radius, cornerHeight: radius, transform: nil)
        container.layer?.addSublayer(shadowLayer)
        container.addSubview(glass)

        // Borderless (no traffic-light close button); closes on Escape / click-away.
        let panel = PaintingPanel(contentRect: NSRect(x: 0, y: 0, width: pw, height: ph),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false        // the rounded shadowLayer replaces the square window shadow
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.contentView = container
        if let wf = self.window?.frame {
            panel.setFrameOrigin(NSPoint(x: (wf.midX - pw / 2).rounded(), y: (wf.midY - ph / 2).rounded()))
        } else {
            panel.centerInScreen(self.window?.screen)   // fall back to screen-center if windowless
        }
        panel.level = .floating
        panel.makeKeyAndOrderFront(nil)
        panel.animateOpen(scaling: glass.layer)
        paintingPanel = panel
    }

    // "<what it does>. Best for <use case>."
    private static func composedExplanation(_ s: SkillFinder.SkillSummary) -> String {
        var what = s.whatItDoes.trimmingCharacters(in: .whitespacesAndNewlines)
        while what.hasSuffix(".") { what.removeLast() }
        var when = s.whenToUse.trimmingCharacters(in: .whitespacesAndNewlines)
        while when.hasSuffix(".") { when.removeLast() }
        if when.lowercased().hasPrefix("when ") { when.removeFirst(5) }   // model may still lead with "When"
        if let f = when.first { when = f.lowercased() + when.dropFirst() }
        // It may also answer in half a sentence, and "Best for you need a plan" isn't one.
        let clause = ["you ", "you're ", "your ", "someone ", "it "].contains { when.hasPrefix($0) }
        return (when.isEmpty ? what + "." : "\(what). Best \(clause ? "when" : "for") \(when).").withoutDashes.withQuotes
    }

    // A themed gradient stand-in when a skill's space image hasn't been cached yet.
    private static func fallbackImage(_ skill: Skill) -> NSImage {
        let size = NSSize(width: 480, height: 360)
        let img = NSImage(size: size)
        img.lockFocus()
        let cols = Palette.gradientColors(skill.id).compactMap { NSColor(cgColor: $0) }
        (NSGradient(colors: cols.count >= 2 ? cols : [.darkGray, .black]))?
            .draw(in: NSRect(origin: .zero, size: size), angle: -60)
        img.unlockFocus()
        return img
    }

    private func rebuildSidebar(_ skill: Skill, isFavorite: Bool, token: Int) {
        sidebarStack.arrangedSubviews.forEach { if $0 !== insight { $0.removeFromSuperview() } }
        if insight.superview == nil { addCard(insight) }
        let creatorName = skill.creator?.name ?? "Local"

        // Source card (avatar + repo + View on GitHub)
        let avatar = SkillArtView(); avatar.translatesAutoresizingMaskIntoConstraints = false
        avatar.layer?.cornerRadius = 8
        avatar.setProfile(skill.creator?.name)
        if let creator = skill.creator?.login {
            if let img = AvatarStore.shared.cached(creator) { avatar.setAvatar(img) } else { AvatarStore.shared.fetch(creator) { [weak self] img in
                guard let self = self, self.artToken == token, let img = img else { return }
                avatar.setAvatar(img) } }
        }
        avatar.widthAnchor.constraint(equalToConstant: 36).isActive = true
        avatar.heightAnchor.constraint(equalToConstant: 36).isActive = true
        let cName = NSTextField(labelWithString: creatorName); cName.font = .skelf(14, .semibold)
        cName.lineBreakMode = .byTruncatingTail; cName.textColor = Theme.ink
        cName.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // The creator's picture and name open their page on GitHub.
        let idRow = PersonRow(views: [avatar, cName])
        idRow.orientation = .horizontal; idRow.alignment = .centerY; idRow.spacing = 10
        idRow.translatesAutoresizingMaskIntoConstraints = false
        if let page = skill.creatorGithubURL {
            idRow.open = { NSWorkspace.shared.open(page) }
            idRow.toolTip = "Open \(creatorName) on GitHub"
        }
        let ghBtn = sidebarButton("View on GitHub", .external, #selector(githubTapped))
        let srcStack = NSStackView(views: skill.skillGithubURL == nil ? [idRow] : [idRow, ghBtn])
        srcStack.orientation = .vertical; srcStack.alignment = .leading; srcStack.spacing = 12
        srcStack.translatesAutoresizingMaskIntoConstraints = false
        addCard(card(srcStack))
        idRow.widthAnchor.constraint(equalTo: srcStack.widthAnchor).isActive = true
        if ghBtn.superview != nil { ghBtn.widthAnchor.constraint(equalTo: srcStack.widthAnchor).isActive = true }

        // Slash command card: the command as a monospace caption, then a Copy button (so the
        // command — the whole point — is never truncated inside the button).
        let slug = NSTextField(labelWithString: skill.initiator)
        slug.font = .monospacedSystemFont(ofSize: 12.5, weight: .medium)
        slug.textColor = Theme.ink
        slug.lineBreakMode = .byTruncatingMiddle
        slug.translatesAutoresizingMaskIntoConstraints = false
        let copyBtn = sidebarButton("Copy", .copy, #selector(copySlashTapped), main: true)
        copyCmdButtonRef = copyBtn
        let cmdStack = NSStackView(views: [slug, copyBtn])
        cmdStack.orientation = .vertical; cmdStack.alignment = .leading; cmdStack.spacing = 9
        cmdStack.translatesAutoresizingMaskIntoConstraints = false
        addCard(card(cmdStack))
        slug.widthAnchor.constraint(equalTo: cmdStack.widthAnchor).isActive = true
        copyBtn.widthAnchor.constraint(equalTo: cmdStack.widthAnchor).isActive = true

        // What is known about it, a row each. What isn't known gets no row.
        var facts: [(String, String)] = []
        if let plugin = skill.plugin { facts.append(("Plugin", plugin)) }
        if let version = skill.version { facts.append(("Version", version)) }
        if skill.category != "uncategorized" { facts.append(("Category", skill.category.capitalized)) }
        if let day = skill.installedAt { facts.append(("Installed", day)) }
        guard !facts.isEmpty else { return }
        let rows = facts.map { metaRow($0.0, $0.1) }
        let meta = NSStackView(views: rows)
        meta.orientation = .vertical; meta.alignment = .leading; meta.spacing = 10
        addCard(card(meta))
        for row in rows { row.widthAnchor.constraint(equalTo: meta.widthAnchor).isActive = true }
    }

    private weak var copyCmdButtonRef: NSButton?
    private var copyRevertToken = 0

    private func addCard(_ c: NSView) {
        sidebarStack.addArrangedSubview(c)
        c.widthAnchor.constraint(equalTo: sidebarStack.widthAnchor).isActive = true
    }

    @objc private func copySlashTapped() {
        guard let s = skill else { return }
        onCopy?(s)
        flashCopied()
    }
    // Briefly confirm the copy on the Copy button, then settle back (mirrors the card's Copy).
    private func flashCopied() {
        guard let b = copyCmdButtonRef else { return }
        name(b, "Copied", .done, main: true)
        copyRevertToken += 1
        let tok = copyRevertToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self, weak b] in
            guard let self = self, self.copyRevertToken == tok else { return }
            if let b = b { self.name(b, "Copy", .copy, main: true) }
        }
    }
    @objc private func githubTapped() {
        guard let url = skill?.skillGithubURL else { return }
        NSWorkspace.shared.open(url)
    }
}

/// A picture and a name that open a page when clicked.
private final class PersonRow: NSStackView {
    var open: (() -> Void)? { didSet { setAccessibilityRole(open == nil ? .group : .button); setAccessibilityElement(open != nil); setAccessibilityLabel(toolTip) } }
    override var toolTip: String? { didSet { setAccessibilityLabel(toolTip) } }
    override func hitTest(_ point: NSPoint) -> NSView? { open == nil ? super.hitTest(point) : frame.contains(point) ? self : nil }
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { open?() }
    }
    override func accessibilityPerformPress() -> Bool { open?(); return open != nil }
    override func resetCursorRects() { if open != nil { addCursorRect(bounds, cursor: .pointingHand) } }
}

// MARK: - Window content (AppKit grid hosted inside a SwiftUI Liquid Glass nav)

// A closure-backed menu item — build folder pickers without @objc plumbing.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { handler() }
}

// A menu mirroring the folder tree; `pick` fires with the chosen folder id.
func folderPickerMenu(_ folders: FolderStore, exclude: String? = nil, pick: @escaping (String) -> Void) -> NSMenu {
    let menu = NSMenu()
    func add(_ id: String, _ depth: Int) {
        guard let node = folders.node(id), id != exclude else { return }
        let title = String(repeating: "    ", count: depth) + (id == folders.rootId ? "All Skills" : node.name)
        menu.addItem(ClosureMenuItem(title: title) { pick(id) })
        for c in node.folders { add(c, depth + 1) }
    }
    add(folders.rootId, 0)
    return menu
}

// Modal text prompt (new / rename folder).
func promptForText(title: String, default def: String, _ done: @escaping (String) -> Void) {
    let alert = NSAlert()
    alert.messageText = title
    alert.addButton(withTitle: "OK")
    alert.addButton(withTitle: "Cancel")
    let tf = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
    tf.stringValue = def
    alert.accessoryView = tf
    alert.window.initialFirstResponder = tf
    if alert.runModal() == .alertFirstButtonReturn {
        let v = tf.stringValue.trimmingCharacters(in: .whitespaces)
        if !v.isEmpty { done(v) }
    }
}

// A collection view that tells a click apart from a drag: it only "activates" an
// item on a clean mouse-up with no drag, so press-and-drag is free to reorder/move.
