// Menu-bar popover, drop-in toast, painting panel, and small reusable controls.

import AppKit
import SwiftUI
import Observation
import QuartzCore
import CoreServices
import ServiceManagement
import Carbon.HIToolbox

final class ActionButton: NSButton {
    var onAction: (() -> Void)?
    @objc func fire() { onAction?() }
}

final class ClickableRow: NSView {
    var onClick: (() -> Void)?

    private var trackingArea: NSTrackingArea?
    private var hovering = false

    override func mouseUp(with event: NSEvent) { onClick?() }
    /// The first click counts, also when another window has the keyboard.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // hover
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = trackingArea { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(t); trackingArea = t
    }
    override func mouseEntered(with event: NSEvent) { hovering = true; updateBackground() }
    override func mouseExited(with event: NSEvent) { hovering = false; updateBackground() }

    private func updateBackground() {
        wantsLayer = true
        layer?.cornerRadius = 0
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = hovering ? Theme.raised.withAlphaComponent(0.7).cgColor : NSColor.clear.cgColor
        }
    }
}

// The centered, Liquid-Glass painting-details panel: takes key focus so it closes on
// Escape and on click-away; fades + springs in on open and fades out on close.
final class PaintingPanel: NSPanel {
    private weak var scaleLayer: CALayer?
    private var closing = false
    override var canBecomeKey: Bool { true }

    func animateOpen(scaling layer: CALayer?) {
        scaleLayer = layer
        alphaValue = 0
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
        }
        // A clear bounce-in: pop up from 0.7 with an underdamped spring (overshoots, then settles).
        springPop(layer, from: 0.7, damping: 9, stiffness: 240)
    }

    override func cancelOperation(_ sender: Any?) { close() }     // Escape
    override func resignKey() { super.resignKey(); close() }       // clicked outside

    override func close() {
        guard !closing else { return }
        closing = true
        if let l = scaleLayer {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15; ctx.allowsImplicitAnimation = true
                l.transform = centerScale(l, 0.96)
            }
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            self.animator().alphaValue = 0
        }, completionHandler: { [weak self] in self?.finishClose() })
    }
    private func finishClose() { super.close() }
}

/// A message that comes down from behind the menu, and goes back up there. The panel around it is
/// clear and never moves.
final class ToastWindow: NSPanel {
    @Observable final class Model {
        var icon = Icon.done
        var message = ""
        var shown = false
    }
    private let model = Model()
    private var next: Task<Void, Never>?
    /// How much of the panel lies behind the menu: there the message waits, out of sight.
    private static let behind: CGFloat = 64

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 340, height: 140),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false                                    // the glass has its own
        ignoresMouseEvents = true
        isFloatingPanel = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = NSHostingView(rootView: ToastView(model: model, behind: Self.behind))
    }
    override var canBecomeKey: Bool { false }

    /// Says `message` for a moment, e.g. "Copied /name".
    func present(_ message: String, icon: Icon, below menu: NSWindow) {
        next?.cancel()
        model.icon = icon
        model.message = message
        level = menu.level
        setFrameOrigin(NSPoint(x: menu.frame.midX - frame.width / 2, y: menu.frame.minY + Self.behind - frame.height))
        order(.below, relativeTo: menu.windowNumber)
        next = Task { [weak self, model] in
            withAnimation(.flow) { model.shown = true }
            try? await Task.sleep(for: .seconds(1.9))
            if !Task.isCancelled { self?.dismiss() }
        }
    }

    func dismiss() {
        next?.cancel()
        guard isVisible else { return }
        next = Task { [weak self, model] in
            withAnimation(.flow) { model.shown = false }
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.orderOut(nil) }
        }
    }
}

private struct ToastView: View {
    let model: ToastWindow.Model
    let behind: CGFloat

    var body: some View {
        HStack(spacing: 8) {
            Image(icon: model.icon, 14)
            Text(model.message).font(.skelf(13)).lineLimit(1).truncationMode(.middle)
        }
        .foregroundStyle(Color.ink)
        .padding(.leading, 13)
        .padding(.trailing, 16)
        .frame(height: 40)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, 24)
        .offset(y: model.shown ? behind : 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// What the line at the top of the menu shows: Skelf's name or the folder's, and the search.
@MainActor @Observable
final class MenuHead {
    var folder: String?
    var query = ""
    var searching = false
    var focus = 0                                            // counted up to put the cursor in the field
    @ObservationIgnored var onQuery: () -> Void = {}

    func open(with text: String = "") {
        withAnimation(.flow) { searching = true }
        if !text.isEmpty {
            query += text
            onQuery()
        }
        focus += 1
    }
    func close() {
        if !query.isEmpty {                                  // the list first: it's the heavy part
            query = ""
            onQuery()
        }
        withAnimation(.flow) { searching = false }
    }
}

/// The line at the top of the menu. Search is a drop of glass with an icon in it. Opened, it
/// stretches over the name, takes the window's drop in, and the last one turns into the cross that
/// closes it again.
private struct MenuHeadView: View {
    let head: MenuHead
    let back: () -> Void
    let openApp: () -> Void
    let options: () -> Void
    @Namespace private var glass

    static let height: CGFloat = 32
    private static let gap: CGFloat = 6

    var body: some View {
        GlassEffectContainer(spacing: Self.gap) {
            HStack(spacing: Self.gap) {
                if !head.searching {
                    title.transition(.opacity)
                    Spacer(minLength: Self.gap)
                }
                search
                if !head.searching {
                    drop(.window, "Open Skelf Window", id: "window", action: openApp)
                }
                drop(head.searching ? .cross : .more, head.searching ? "Close Search" : "Settings and Options", id: "end",
                     action: head.searching ? head.close : options)
            }
        }
        .frame(height: Self.height)
        .buttonStyle(.plain)
        .foregroundStyle(Color.ink)
    }

    @ViewBuilder private var title: some View {
        if let folder = head.folder {
            Button(action: back) {
                HStack(spacing: 7) {
                    Image(icon: .back, 14)
                    Text(folder).font(.skelf(17, .bold)).lineLimit(1).truncationMode(.tail)
                }
                .frame(height: Self.height)
                .contentShape(.rect)
            }
            .help(folder)
            .accessibilityLabel("Back from \(folder)")
            .id(folder)
            .transition(.blurReplace)
        } else {
            SkelfName().padding(.leading, 2).transition(.blurReplace)
        }
    }

    private var search: some View {
        HStack(spacing: 0) {
            Button { head.open() } label: {
                Image(icon: .search, 14).frame(width: Self.height, height: Self.height).contentShape(.circle)
            }
            .help("Search")
            .accessibilityLabel("Search")
            if head.searching {
                SearchInput(query: Binding { head.query } set: { head.query = $0; head.onQuery() }, focus: head.focus,
                            eager: true, onLeave: { if head.query.isEmpty { head.close() } }, onCancel: head.close)
                    .padding(.trailing, 12)
                    .transition(.opacity)
            }
        }
        .frame(minWidth: Self.height, maxWidth: head.searching ? .infinity : Self.height, alignment: .leading)
        .frame(height: Self.height)
        .clipShape(.capsule)
        .glassEffect(.regular.interactive(), in: .capsule)
        .glassEffectID("search", in: glass)
    }

    private func drop(_ icon: Icon, _ name: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack { Image(icon: icon, 14).id(icon).transition(.blurReplace) }
                .frame(width: Self.height, height: Self.height)
                .contentShape(.circle)
        }
        .help(name)
        .accessibilityLabel(name)
        .glassEffect(.regular.interactive(), in: .circle)
        .glassEffectID(id, in: glass)
        .glassEffectTransition(.matchedGeometry)
    }
}

/// Menu-bar popover. Top level shows two grouped containers: Favorites (copy icon)
/// and Folders (chevron, drill-in). Search reaches every skill.
final class PopoverListController: NSViewController {
    private let store: SkillStore
    private let favorites: Favorites
    private let folders: FolderStore
    var onCopy: ((Skill) -> Void)?
    var onOpen: ((Skill) -> Void)?
    var onOpenApp: (() -> Void)?
    var onRefresh: (() -> Void)?
    var onSettings: (() -> Void)?
    var onQuit: (() -> Void)?

    private var currentId: String
    private let head = MenuHead()
    private var query: String { head.query }

    // On-device AI search (Foundation Models), mirroring the main window's grid finder.
    private var aiRanked: (query: String, ids: [String])?
    private var pendingRankQuery: String?
    private var rankTask: Task<Void, Never>?
    private var searchReloadWork: DispatchWorkItem?   // debounces the per-keystroke results rebuild

    private lazy var top = NSHostingView(rootView: MenuHeadView(
        head: head, back: { [weak self] in self?.goBack() }, openApp: { [weak self] in self?.onOpenApp?() },
        options: { [weak self] in DispatchQueue.main.async { self?.showOptions() } }))
    private let scroll = NSScrollView()
    private let doc = FlippedView()
    private let contentStack = NSStackView()
    private var toastWindow: ToastWindow?
    /// The space around and between everything in the menu.
    private static let margin: CGFloat = 12

    init(store: SkillStore, favorites: Favorites, folders: FolderStore) {
        self.store = store; self.favorites = favorites; self.folders = folders
        self.currentId = folders.rootId
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Each time the popover opens, start fresh at the top.
    func prepareForShow() {
        currentId = folders.rootId
        head.query = ""
        head.searching = false
        aiRanked = nil; pendingRankQuery = nil
        rankTask?.cancel(); rankTask = nil
        searchReloadWork?.cancel(); searchReloadWork = nil
        toastWindow?.dismiss()
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 460))
        // The page's color over the popover's glass: clear glass took its color from the desktop, and
        // the words on it went under when that was the other way around from the app's look.
        let page = ColorView(Theme.page.withAlphaComponent(0.88))
        page.frame = root.bounds
        page.autoresizingMask = [.width, .height]
        root.addSubview(page)

        head.onQuery = { [weak self] in self?.queryChanged() }
        top.sizingOptions = []
        top.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(top)

        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(scroll)
        doc.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = doc
        contentStack.orientation = .vertical
        contentStack.alignment = .leading
        contentStack.spacing = Self.margin
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(contentStack)

        let clip = scroll.contentView
        let safe = root.safeAreaLayoutGuide      // inside the popover's shape, below its arrow
        NSLayoutConstraint.activate([
            // Hard-lock the popover width so content never changes it. `preferredContentSize`
            // (set in resizeToFit) only *prefers* 320; without this, a long skill/folder name
            // whose label won't compress lets the popover widen to fit. With the width pinned,
            // those labels truncate instead and the popover stays a constant width.
            safe.widthAnchor.constraint(equalToConstant: 320),

            top.topAnchor.constraint(equalTo: safe.topAnchor, constant: Self.margin),
            top.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: Self.margin),
            top.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -Self.margin),
            top.heightAnchor.constraint(equalToConstant: MenuHeadView.height),

            scroll.topAnchor.constraint(equalTo: top.bottomAnchor),        // the margin scrolls, so no shadow is cut
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: safe.bottomAnchor),

            doc.topAnchor.constraint(equalTo: clip.topAnchor),
            doc.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            doc.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            doc.widthAnchor.constraint(equalTo: clip.widthAnchor),

            contentStack.topAnchor.constraint(equalTo: doc.topAnchor, constant: Self.margin),
            contentStack.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: Self.margin),
            contentStack.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -Self.margin),
            contentStack.bottomAnchor.constraint(equalTo: doc.bottomAnchor, constant: -Self.margin)
        ])
        view = root
    }

    /// "Copied /name", when you copy from the menu bar.
    private func showCopiedToast(_ skill: Skill) {
        guard let pop = view.window else { return }
        let tw = toastWindow ?? ToastWindow()
        toastWindow = tw
        tw.present("Copied \(skill.initiator)", icon: .done, below: pop)
    }

    /// The toast lives with the menu — when the popover collapses, so does the toast.
    func dismissToast() { toastWindow?.dismiss() }

    // Size the popover to fit its content (shrink when few items; cap + scroll when many).
    private func resizeToFit() {
        view.layoutSubtreeIfNeeded()
        // The margin above, the line with the name and the search, the margin below, then the rows.
        let head = Self.margin + MenuHeadView.height + Self.margin
        let rows = min(430, contentStack.fittingSize.height + Self.margin)
        preferredContentSize = NSSize(width: 320, height: max(150, head + rows))
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(nil)            // or the first button wears the focus ring
        SkillFinder.shared.prewarm()                    // warm the on-device model for a snappy first query
    }

    /// Whoever starts typing is searching: what's typed while the field isn't there opens it. True
    /// if the key has been used up here.
    ///
    /// Space and Return never get past this. The status-item button would take them as a click on
    /// itself and close the menu.
    func type(_ event: NSEvent) -> Bool {
        let editor = view.window?.firstResponder as? NSTextView
        let held = event.modifierFlags.intersection([.command, .control])
        if held == .command, event.charactersIgnoringModifiers == "f" {
            head.open()
            return true
        }
        if event.keyCode == 36 { return true }
        if event.keyCode == 49 {
            editor?.insertText(" ", replacementRange: editor?.selectedRange() ?? NSRange())
            return true
        }
        guard editor == nil, held.isEmpty, let typed = event.characters,
              typed.unicodeScalars.allSatisfy(CharacterSet.alphanumerics.union(.punctuationCharacters).contains), !typed.isEmpty else { return false }
        head.open(with: typed)
        return true
    }

    /// Escape closes the search first. False if there is none, and the menu closes.
    func closeSearch() -> Bool {
        guard head.searching else { return false }
        head.close()
        return true
    }

    func reload() {
        if folders.node(currentId) == nil { currentId = folders.rootId }
        contentStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let searching = !q.isEmpty

        let folder = searching || currentId == folders.rootId ? nil : folders.node(currentId)?.name
        if head.folder != folder { withAnimation(.flow) { head.folder = folder } }

        if searching {
            // Global search — SAME scope, fields, and ordering as the main app window
            // (every folder + every skill; matched on name/description/category/source;
            // enabled before off, name order), so search behaves identically in both.
            let foundFolders = folders.allFolders().filter { $0.name.lowercased().contains(q) }
            var matched = store.skills.filter { $0.matches(q) }

            // On-device AI fallback (same behavior as the main window grid): when a literal
            // search finds little but the query reads like a task, rank by what skills do.
            let rawQuery = query.trimmingCharacters(in: .whitespaces)
            if SkillFinder.shared.isAvailable, Self.looksLikeNaturalLanguage(rawQuery), matched.count <= 2 {
                if let ranked = aiRanked, ranked.query == q {
                    let byId = Dictionary(store.skills.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                    let aiSkills = ranked.ids.compactMap { byId[$0] }
                    let aiIds = Set(ranked.ids)
                    matched = aiSkills + matched.filter { !aiIds.contains($0.id) }
                } else {
                    startAIRank(for: q, rawQuery: rawQuery)
                }
            }

            let ordered = matched.filter { $0.enabled } + matched.filter { !$0.enabled }
            if ordered.isEmpty && foundFolders.isEmpty {
                let words = query.trimmingCharacters(in: .whitespaces)
                addEmpty(pendingRankQuery != nil ? .searching(words) : .searchNoResults(words))
            } else {
                if !foundFolders.isEmpty { addCard(foundFolders.map { folderRow($0) }) }
                if !ordered.isEmpty { addCard(ordered.map { skillRow($0) }) }
            }
        } else if currentId == folders.rootId {
            let favs = favorites.ordered(store.skills.filter { favorites.isFavorite($0.id) })
            let folderRows = folders.menuBarFolders().map { folderRow($0) }   // only user-opted-in folders
            if favs.isEmpty && folderRows.isEmpty {
                addEmpty(store.skills.isEmpty ? .noSkills : .nothingInMenuBar)
            } else {
                if !favs.isEmpty { addCard(favs.map { skillRow($0) }) }
                if !folderRows.isEmpty { addCard(folderRows) }
            }
        } else {
            let skills = favorites.ordered(folders.skillIds(in: currentId).compactMap { id in store.skills.first { $0.id == id } })
            let subRows = folders.childFolders(of: currentId).map { folderRow($0) }
            if skills.isEmpty && subRows.isEmpty { addEmpty(.emptyFolder) } else {
                if !skills.isEmpty { addCard(skills.map { skillRow($0) }) }
                if !subRows.isEmpty { addCard(subRows) }
            }
        }
        resizeToFit()
    }

    // --- section + card construction ---

    private func addCard(_ rows: [NSView]) {
        let c = card(rows)
        contentStack.addArrangedSubview(c)
        c.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }

    /// The same empty states as the window, smaller, with even space around them.
    private func addEmpty(_ kind: EmptyKind) {
        let host = NSHostingView(rootView: EmptyState(kind: kind, compact: true).padding(.top, 10).padding(.bottom, 14)
            .frame(maxWidth: .infinity))
        host.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(host)
        host.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }

    private func card(_ rows: [NSView]) -> NSView {
        let v = NSStackView()
        v.orientation = .vertical
        v.spacing = 0
        v.alignment = .leading
        v.translatesAutoresizingMaskIntoConstraints = false
        for (i, r) in rows.enumerated() {
            v.addArrangedSubview(r)
            r.widthAnchor.constraint(equalTo: v.widthAnchor).isActive = true
            r.heightAnchor.constraint(equalToConstant: 46).isActive = true
            if i < rows.count - 1 {
                let sep = NSBox()
                sep.boxType = .separator
                sep.translatesAutoresizingMaskIntoConstraints = false
                v.addArrangedSubview(sep)
                sep.widthAnchor.constraint(equalTo: v.widthAnchor).isActive = true
                sep.heightAnchor.constraint(equalToConstant: 1).isActive = true
            }
        }
        // Liquid Glass card: the row stack rides inside a glass effect view (rounded via
        // cornerRadius).
        let n = rows.count
        let h = CGFloat(n * 46 + max(0, n - 1))
        let glass = NSGlassEffectView()
        glass.cornerRadius = 12
        glass.style = .regular
        glass.contentView = v
        glass.translatesAutoresizingMaskIntoConstraints = false
        glass.heightAnchor.constraint(equalToConstant: h).isActive = true
        // Bind the row stack to the glass width so the rows (and their truncating labels) are
        // actually bounded — otherwise a long name lets the inner stack, and the popover, grow.
        let vWidth = v.widthAnchor.constraint(equalTo: glass.widthAnchor)
        vWidth.priority = .required - 1
        vWidth.isActive = true
        return glass
    }

    // --- rows ---

    private func makeRow(icon: NSView, title: String, note: String?, noteLabel: String? = nil, dim: Bool,
                         trailing: NSView, onBody: @escaping () -> Void) -> ClickableRow {
        let row = ClickableRow()
        row.onClick = onBody
        row.translatesAutoresizingMaskIntoConstraints = false
        icon.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(icon)
        let t = NSTextField(labelWithString: title)
        t.font = .skelf(13.5)
        t.allowsExpansionToolTips = true
        t.lineBreakMode = .byTruncatingTail
        t.usesSingleLineMode = true
        t.cell?.truncatesLastVisibleLine = true
        // Yield width and truncate with "…"; never grow the row to fit a long name.
        t.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if dim { t.textColor = Theme.quiet }
        t.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(t)
        // At the end of the row: how many are in a folder, or that a skill is off.
        let n = NSTextField(labelWithString: note ?? "")
        n.font = .skelf(13)
        n.textColor = Theme.quiet
        n.setAccessibilityLabel(noteLabel)
        n.setContentCompressionResistancePriority(.required, for: .horizontal)
        n.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(n)
        trailing.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(trailing)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 11),
            icon.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            t.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            t.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            n.firstBaselineAnchor.constraint(equalTo: t.firstBaselineAnchor),
            n.trailingAnchor.constraint(equalTo: trailing.leadingAnchor, constant: -8),
            trailing.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12),
            trailing.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            t.trailingAnchor.constraint(lessThanOrEqualTo: n.leadingAnchor, constant: -8)
        ])
        return row
    }

    private func skillRow(_ skill: Skill) -> NSView {
        let copyBtn = ActionButton()
        copyBtn.isBordered = false
        copyBtn.bezelStyle = .regularSquare
        copyBtn.imageScaling = .scaleProportionallyDown
        copyBtn.image = Icon.copy.image(label: "Copy")
        copyBtn.contentTintColor = Theme.quiet
        copyBtn.toolTip = "Copy \(skill.initiator)"
        copyBtn.target = copyBtn
        copyBtn.action = #selector(ActionButton.fire)
        copyBtn.wantsLayer = true
        copyBtn.widthAnchor.constraint(equalToConstant: 24).isActive = true
        copyBtn.heightAnchor.constraint(equalToConstant: 24).isActive = true
        copyBtn.onAction = { [weak self, weak copyBtn] in
            self?.onCopy?(skill)
            self?.showCopiedToast(skill)                                        // toast: "Copied /name"
            copyBtn?.image = Icon.done.image(label: "Copied")
            copyBtn?.contentTintColor = Theme.ink
            springPop(copyBtn?.layer, from: 0.4, damping: 10, stiffness: 360)   // the copy confirmation pops, not the menu bar
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                copyBtn?.image = Icon.copy.image(label: "Copy")
                copyBtn?.contentTintColor = Theme.quiet
            }
        }
        let row = makeRow(icon: skillThumb(skill), title: skill.name, note: skill.enabled ? nil : "Off", dim: !skill.enabled,
                          trailing: copyBtn) { [weak self] in self?.onOpen?(skill) }
        return row
    }

    // The little square shows the skill's own painting (same as its grid card), with the
    // generated themed art as the instant fallback while the painting downloads.
    private func skillThumb(_ skill: Skill) -> NSView {
        let t = RowThumb()
        t.translatesAutoresizingMaskIntoConstraints = false
        t.widthAnchor.constraint(equalToConstant: 30).isActive = true
        t.heightAnchor.constraint(equalToConstant: 30).isActive = true
        if let picture = ArtStore.shared.picture(skill.id) { t.setCG(picture) } else {
            t.setCG(SkillArtView.themedImage(skill))
            ArtStore.shared.fetch(skill) { [weak t] picture in
                if let picture { t?.setCG(picture) }
            }
        }
        t.alphaValue = skill.enabled ? 1.0 : 0.5
        return t
    }

    // Creator folders show the creator's GitHub avatar; user folders keep the folder glyph.
    private func folderThumb(_ node: FolderStore.Node) -> NSView {
        guard node.autoCreator != nil else { return folderIcon() }
        let t = RowThumb()
        t.translatesAutoresizingMaskIntoConstraints = false
        t.widthAnchor.constraint(equalToConstant: 30).isActive = true
        t.heightAnchor.constraint(equalToConstant: 30).isActive = true
        let creator = node.creatorLogin
        if let img = creator.flatMap(AvatarStore.shared.cached) { t.setImage(img) } else {
            t.setCG(SkillArtView.profileImage(node.name))
            guard let creator = creator else { return t }
            AvatarStore.shared.fetch(creator) { [weak t] img in
                guard let t = t, let img = img else { return }; t.setImage(img)
            }
        }
        return t
    }

    private func folderRow(_ node: FolderStore.Node) -> NSView {
        let chev = NSImageView()
        chev.image = Icon.next.image(label: "Open folder")
        chev.contentTintColor = Theme.muted
        chev.imageScaling = .scaleProportionallyDown
        chev.translatesAutoresizingMaskIntoConstraints = false
        chev.widthAnchor.constraint(equalToConstant: 11).isActive = true
        chev.heightAnchor.constraint(equalToConstant: 14).isActive = true
        let skills = node.skills.count, subfolders = node.folders.count
        let row = makeRow(icon: folderThumb(node), title: node.name, note: (skills + subfolders).formatted(),
                          noteLabel: whatIsInside(skills: skills, folders: subfolders),
                          dim: false, trailing: chev) { [weak self] in self?.enter(node.id) }
        return row
    }

    private func folderIcon() -> NSView {
        let box = NSView()
        box.wantsLayer = true
        box.layer?.cornerRadius = 7
        view.effectiveAppearance.performAsCurrentDrawingAppearance { box.layer?.backgroundColor = Theme.raised.cgColor }
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: 30).isActive = true
        box.heightAnchor.constraint(equalToConstant: 30).isActive = true
        let iv = NSImageView()
        iv.image = Icon.folder.image(label: "Folder")
        iv.contentTintColor = Theme.ink
        iv.imageScaling = .scaleProportionallyDown
        iv.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(iv)
        iv.centerXAnchor.constraint(equalTo: box.centerXAnchor).isActive = true
        iv.centerYAnchor.constraint(equalTo: box.centerYAnchor).isActive = true
        iv.widthAnchor.constraint(equalToConstant: 16).isActive = true
        iv.heightAnchor.constraint(equalToConstant: 16).isActive = true
        return box
    }

    // --- navigation ---

    private func goBack() {
        if let p = folders.node(currentId)?.parent { currentId = p; reload(); slideContent(from: -38) }
    }
    private func enter(_ id: String) {
        // Entering a folder from search results leaves search behind, so reload() shows the
        // folder's contents (not the global results) and the field closes.
        currentId = id
        if head.searching {
            head.query = ""
            withAnimation(.flow) { head.searching = false }
        }
        reload()
        slideContent(from: 38)
    }

    // Springy directional slide between folder views (drill-in slides from the right, back from the left).
    private func slideContent(from dx: CGFloat) {
        guard !AppSettings.shared.reduceMotion else { return }
        let slide = CASpringAnimation(keyPath: "transform.translation.x")
        slide.fromValue = dx
        slide.toValue = 0
        slide.damping = 17
        slide.stiffness = 260
        slide.mass = 1
        slide.duration = slide.settlingDuration
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.22
        contentStack.wantsLayer = true
        contentStack.layer?.add(slide, forKey: "slide")
        contentStack.layer?.add(fade, forKey: "fade")
    }
    @objc private func openApp() { onOpenApp?() }

    @objc private func showOptions() {
        let menu = NSMenu()
        let open = NSMenuItem(title: "Open Skelf Window", action: #selector(openApp), keyEquivalent: "")
        open.target = self; menu.addItem(open)
        let refresh = NSMenuItem(title: "Refresh Skills", action: #selector(refreshTapped), keyEquivalent: "r")
        refresh.target = self; menu.addItem(refresh)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(settingsTapped), keyEquivalent: ",")
        settings.target = self; menu.addItem(settings)
        let sounds = NSMenuItem(title: "Play Sounds", action: #selector(toggleSounds), keyEquivalent: "")
        sounds.target = self; sounds.state = Sound.enabled ? .on : .off; menu.addItem(sounds)
        let updates = NSMenuItem(title: "Check for Updates…", action: #selector(checkUpdatesTapped), keyEquivalent: "")
        updates.target = self; menu.addItem(updates)
        menu.addItem(.separator())
        let about = NSMenuItem(title: "About Skelf", action: #selector(aboutTapped), keyEquivalent: "")
        about.target = self; menu.addItem(about)
        menu.addItem(.separator())
        // "Quit Completely" is the one place that fully exits and removes the menu-bar icon —
        // ⌘Q and closing the window only tuck Skelf back into the menu bar.
        let quit = NSMenuItem(title: "Quit Completely", action: #selector(quitTapped), keyEquivalent: "")
        quit.target = self; menu.addItem(quit)
        menu.popUp(positioning: nil, at: NSPoint(x: top.bounds.maxX - MenuHeadView.height, y: top.bounds.maxY + 6), in: top)
    }

    @objc private func refreshTapped() { onRefresh?() }
    @objc private func settingsTapped() { onSettings?() }
    @objc private func quitTapped() { onQuit?() }

    @objc private func toggleSounds() { Sound.setEnabled(!Sound.enabled); AppSettings.shared.playSounds = Sound.enabled }

    @objc private func checkUpdatesTapped() { Updater.checkManually() }

    @objc private func aboutTapped() {
        let a = NSAlert()
        a.messageText = "Skelf"
        a.informativeText = "A menu-bar browser for your installed Claude Code skills.\n\n\(store.skills.count) skills installed.".withoutOrphans
        a.addButton(withTitle: "OK")
        a.runModal()
    }

    private static func looksLikeNaturalLanguage(_ s: String) -> Bool {
        s.split(separator: " ").count >= 2
    }

    /// Ask the on-device model to rank skills for `q`, then re-reload with the ranking.
    /// One request in flight; a query change cancels it. Failures keep the substring list.
    private func startAIRank(for q: String, rawQuery: String) {
        guard pendingRankQuery != q else { return }
        pendingRankQuery = q
        rankTask?.cancel()
        let candidates = store.skills
        rankTask = Task { @MainActor [weak self] in
            let ids = await SkillFinder.shared.rank(query: rawQuery, candidates: candidates)
            guard let self = self, !Task.isCancelled else { return }
            self.pendingRankQuery = nil
            guard let ids = ids, self.query.trimmingCharacters(in: .whitespaces).lowercased() == q else { return }
            self.aiRanked = (q, ids)
            self.reload()
        }
    }

    private var lastQuery = ""
    private func queryChanged() {
        if query != lastQuery {                 // a new search invalidates any AI ranking in flight/cached
            aiRanked = nil; pendingRankQuery = nil
            rankTask?.cancel(); rankTask = nil
            if SkillFinder.shared.isAvailable && !query.isEmpty { SkillFinder.shared.prewarm() }
        }
        lastQuery = query
        // Rebuilding the results (Liquid-Glass cards + layout) is heavy enough that doing it on
        // every keystroke stalls the field editor's redraw, so typed characters appear late.
        // Debounce it: the field updates instantly; the list refreshes a beat after typing pauses.
        searchReloadWork?.cancel()
        if query.isEmpty { return reload() }
        let work = DispatchWorkItem { [weak self] in self?.reload() }
        searchReloadWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }
}

// MARK: - App delegate
