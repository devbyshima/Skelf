// A minimal Liquid Glass hover tip for skill cards — it replaces the cramped yellow system
// tooltip with a small glass card showing only the relevant essentials (name, the slash
// command you'd copy, and the creator). One shared, reused panel: it fades in after a short
// rest on a card and out on exit, with corners that match the app's other glass surfaces.

import AppKit

final class SkillHoverTip {
    static let shared = SkillHoverTip()

    private let panel: NSPanel
    private let glass = NSGlassEffectView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let cmdLabel = NSTextField(labelWithString: "")
    private let metaLabel = NSTextField(labelWithString: "")
    private let stack = NSStackView()
    private var pending: DispatchWorkItem?
    private var shownFor: String?

    private let maxWidth: CGFloat = 268
    private let padX: CGFloat = 14, padY: CGFloat = 11

    private init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 240, height: 72),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.ignoresMouseEvents = true                 // a tip, never a hover target
        panel.hidesOnDeactivate = true
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        let container = NSView(); container.wantsLayer = true
        panel.contentView = container

        glass.cornerRadius = 14                          // matches the toast / popover glass
        glass.style = .regular
        glass.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(glass)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: container.topAnchor),
            glass.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: container.trailingAnchor)
        ])

        for l in [nameLabel, cmdLabel, metaLabel] { l.lineBreakMode = .byTruncatingTail; l.maximumNumberOfLines = 1 }
        nameLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        nameLabel.textColor = .labelColor
        cmdLabel.font = skelfMono(.callout, .medium)
        cmdLabel.textColor = .controlAccentColor
        metaLabel.font = .systemFont(ofSize: 11, weight: .regular)
        metaLabel.textColor = .secondaryLabelColor

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(nameLabel)
        stack.addArrangedSubview(cmdLabel)
        stack.addArrangedSubview(metaLabel)

        let inner = NSView()
        inner.translatesAutoresizingMaskIntoConstraints = false
        inner.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: inner.leadingAnchor, constant: padX),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: inner.trailingAnchor, constant: -padX),
            stack.topAnchor.constraint(equalTo: inner.topAnchor, constant: padY),
            stack.bottomAnchor.constraint(equalTo: inner.bottomAnchor, constant: -padY)
        ])
        glass.contentView = inner
    }

    private var targetCursor: NSPoint = .zero
    private var curScreen: NSScreen?
    private var pendingSkill: Skill?

    /// Show the tip for a card after a brief rest (so flicking across cards doesn't flash it).
    /// `cursor` is the pointer location in screen coordinates (NSEvent.mouseLocation).
    func schedule(for skill: Skill, at cursor: NSPoint, on screen: NSScreen?) {
        targetCursor = cursor; curScreen = screen; pendingSkill = skill
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.present() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Track the pointer: reposition the tip (or just remember where it'll appear).
    func update(cursor: NSPoint) {
        targetCursor = cursor
        if panel.isVisible { place(near: cursor) }
    }

    /// Cancel a pending tip and fade out any visible one.
    func cancel() {
        pending?.cancel(); pending = nil
        shownFor = nil; pendingSkill = nil
        guard panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self = self else { return }
            if self.panel.alphaValue == 0 { self.panel.orderOut(nil) }
        })
    }

    /// Put the tip just below-right of the pointer (flipping above / clamping to the screen).
    private func place(near cursor: NSPoint) {
        let w = panel.frame.width, h = panel.frame.height
        let vf = (curScreen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 2000, height: 1200)
        var x = cursor.x + 14
        var y = cursor.y - 18 - h                       // below the pointer
        if y < vf.minY + 6 { y = cursor.y + 18 }        // no room below → above it
        x = max(vf.minX + 6, min(x, vf.maxX - w - 6))
        y = max(vf.minY + 6, min(y, vf.maxY - h - 6))
        panel.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
    }

    private func present() {
        guard let skill = pendingSkill else { return }
        nameLabel.stringValue = skill.name
        cmdLabel.stringValue = skill.initiator
        let creator = skill.creator?.name ?? (skill.source == "local" ? "" : skill.source)
        var meta = creator.isEmpty ? "" : "by \(creator)"
        if !skill.enabled { meta += meta.isEmpty ? "Disabled" : "  ·  off" }
        metaLabel.stringValue = meta
        metaLabel.isHidden = meta.isEmpty

        // Size to content (single-line labels → width is the widest label, capped).
        let textW = ceil(max(nameLabel.intrinsicContentSize.width,
                             cmdLabel.intrinsicContentSize.width,
                             metaLabel.isHidden ? 0 : metaLabel.intrinsicContentSize.width))
        let w = min(textW + padX * 2, maxWidth)
        panel.setContentSize(NSSize(width: w, height: 200))
        panel.contentView?.layoutSubtreeIfNeeded()
        let h = ceil(stack.fittingSize.height) + padY * 2
        panel.setContentSize(NSSize(width: w, height: h))

        place(near: targetCursor)

        if shownFor == skill.id, panel.isVisible {
            panel.alphaValue = 1
        } else {
            panel.alphaValue = 0
            panel.orderFront(nil)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        }
        shownFor = skill.id
    }
}
