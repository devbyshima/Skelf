// The collection view, adaptive flow layout, section header, and grid view controller.

import AppKit
import SwiftUI
import Observation
import QuartzCore
import CoreServices
import ServiceManagement
import Carbon.HIToolbox

final class GridCollectionView: NSCollectionView {
    var onActivate: ((IndexPath) -> Void)?
    private var downIP: IndexPath?

    /// The cards have been placed: the moment to have them travel, before anything is drawn.
    var onPlaced: (() -> Void)?

    /// A row more above and below than can be seen, so the cards that come in or go out when the
    /// columns change are there to do it.
    override var preparedContentRect: NSRect {
        get {
            let row = (collectionViewLayout as? CardFlowLayout)?.rowHeight ?? 0
            return super.preparedContentRect.union(visibleRect.insetBy(dx: 0, dy: -row)).intersection(bounds)
        }
        set { super.preparedContentRect = newValue }
    }
    override func layout() {
        super.layout()
        onPlaced?()
    }

    /// Told when the window's edge is taken hold of, and when it's let go.
    var onHold: ((Bool) -> Void)?
    override func viewWillStartLiveResize() {
        super.viewWillStartLiveResize()
        onHold?(true)
    }
    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        onHold?(false)
    }

    // A single click on a tile opens it. (Drag-and-drop / reorder were removed, so
    // there's no gesture tracking — just press-then-release on the same item.)
    override func mouseDown(with event: NSEvent) {
        downIP = indexPathForItem(at: convert(event.locationInWindow, from: nil))
        super.mouseDown(with: event)
    }
    override func mouseUp(with event: NSEvent) {
        let ip = downIP
        super.mouseUp(with: event)
        let upIP = indexPathForItem(at: convert(event.locationInWindow, from: nil))
        if let ip = ip, ip == upIP, event.clickCount == 1 { onActivate?(ip) }
        downIP = nil
    }
}

// Lays cards out in a fixed number of columns (4), each a PORTRAIT rectangle (height
// derived from width by the original 300:224 ratio). Card width = viewport/columns, so
// the cards shrink/grow with the window — recomputed live (shouldInvalidateLayout on
// width change) so they adapt instantly.
// A fully custom grid layout. We DON'T subclass NSCollectionViewFlowLayout because, when
// hosted inside a SwiftUI NavigationStack, the flow layout derives its column count from a
// stale (tiny) measurement width and never recovers it — even a fresh instance at the real
// 920pt width still wrapped after 2 columns. This layout positions every item/header frame
// itself from the live clip width, so the column count truly flows with the window.
final class CardFlowLayout: NSCollectionViewLayout {
    static let aspect: CGFloat = 300.0 / 224.0   // height / width — portrait
    // The column count is NOT fixed: it flows with the window. We aim each card at
    // ~targetWidth, fit as many whole columns as the available width allows (never below
    // minWidth), then share the slack so the row fills evenly. Cards stay portrait.
    static let targetWidth: CGFloat = 210
    static let minWidth: CGFloat = 150
    let interitem: CGFloat = 14
    let lineSpacing: CGFloat = 14
    let inset = NSEdgeInsets(top: 6, left: 18, bottom: 18, right: 18)
    let headerHeight: CGFloat = 32
    /// The sections with a title over them. The rest follow on from the one before, in the same row.
    var titled: (Int) -> Bool = { _ in false }

    private var itemAttrs: [IndexPath: NSCollectionViewLayoutAttributes] = [:]
    private var headerAttrs: [IndexPath: NSCollectionViewLayoutAttributes] = [:]
    private var contentSize: NSSize = .zero
    private var lastWidth: CGFloat = 0
    private(set) var rowHeight: CGFloat = 0
    private(set) var columns = 0

    /// How everything lay before the number of columns last changed, until `takeBefore`.
    struct Before { let columns: Int; let cards: [IndexPath: NSRect]; let titles: [IndexPath: NSRect] }
    private var before: Before?
    func takeBefore() -> Before? { defer { before = nil }; return before }

    private static func columns(in avail: CGFloat, _ interitem: CGFloat) -> Int {
        var cols = max(1, floor((avail + interitem) / (targetWidth + interitem)))
        while cols > 1 && floor((avail - (cols - 1) * interitem) / cols) < minWidth { cols -= 1 }
        return max(1, Int(cols))
    }

    private func layoutWidth(_ cv: NSCollectionView) -> CGFloat {
        // The scroll view's visible (clip) width is the true width; the documentView's own
        // bounds is content-driven and unreliable here.
        cv.enclosingScrollView?.contentView.bounds.width ?? cv.bounds.width
    }

    override func prepare() {
        super.prepare()
        let old = Before(columns: columns, cards: itemAttrs.mapValues(\.frame), titles: headerAttrs.mapValues(\.frame))
        itemAttrs.removeAll(keepingCapacity: true)
        headerAttrs.removeAll(keepingCapacity: true)
        guard let cv = collectionView else { contentSize = .zero; return }
        let width = layoutWidth(cv)
        lastWidth = width
        guard width > 1 else { contentSize = NSSize(width: max(width, 1), height: 0); return }

        let avail = width - inset.left - inset.right
        var colsI = Self.columns(in: avail, interitem)
        // At the very edge between two numbers of columns the one that's there stays, so a hand that
        // isn't quite still doesn't send the cards back and forth.
        if columns > 0, colsI != columns, [-10, 10].contains(where: { Self.columns(in: avail + $0, interitem) == columns }) { colsI = columns }
        if columns > 0, colsI != columns, !old.cards.isEmpty, before == nil { before = old }
        columns = colsI
        // To the half point, which is a pixel on a Retina display: with whole points the cards would
        // tremble while the window grows.
        func pixel(_ x: CGFloat) -> CGFloat { (x * 2).rounded(.down) / 2 }
        let step = (avail + interitem) / CGFloat(colsI)      // from one card to the next
        let itemW = pixel(step - interitem)
        let itemH = pixel(itemW * CardFlowLayout.aspect)

        var y: CGFloat = inset.top
        var slot = 0                                         // the next free place, counted from `y`
        rowHeight = itemH + lineSpacing
        func endRow() {
            y += CGFloat((slot + colsI - 1) / colsI) * (itemH + lineSpacing)
            slot = 0
        }
        for s in 0..<cv.numberOfSections {
            if titled(s) {
                endRow()
                let hip = IndexPath(item: 0, section: s)
                let h = NSCollectionViewLayoutAttributes(forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader, with: hip)
                h.frame = NSRect(x: 0, y: y, width: width, height: headerHeight)
                headerAttrs[hip] = h
                y += headerHeight
            }
            for i in 0..<cv.numberOfItems(inSection: s) {
                let x = pixel(inset.left + CGFloat(slot % colsI) * step)
                let iy = y + CGFloat(slot / colsI) * (itemH + lineSpacing)
                let ip = IndexPath(item: i, section: s)
                let a = NSCollectionViewLayoutAttributes(forItemWith: ip)
                a.frame = NSRect(x: x, y: iy, width: itemW, height: itemH)
                itemAttrs[ip] = a
                slot += 1
            }
        }
        endRow()
        contentSize = NSSize(width: width, height: y - lineSpacing + inset.bottom)
    }

    override var collectionViewContentSize: NSSize { contentSize }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        var out: [NSCollectionViewLayoutAttributes] = []
        for (_, a) in headerAttrs where a.frame.intersects(rect) { out.append(a) }
        for (_, a) in itemAttrs where a.frame.intersects(rect) { out.append(a) }
        return out
    }
    override func layoutAttributesForItem(at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        itemAttrs[indexPath]
    }
    override func layoutAttributesForSupplementaryView(ofKind elementKind: NSCollectionView.SupplementaryElementKind,
                                                       at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        elementKind == NSCollectionView.elementKindSectionHeader ? headerAttrs[indexPath] : nil
    }

    // Re-lay-out only when the visible width changes (not on vertical scroll).
    override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool {
        guard let cv = collectionView else { return false }
        return abs(layoutWidth(cv) - lastWidth) > 0.5
    }
}

// The title over the skills that are turned off. Folders and the skills in use need none.
final class SectionHeaderView: NSView {
    static let id = NSUserInterfaceItemIdentifier("SectionHeader")
    let label = NSTextField(labelWithString: "")
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        label.font = .skelf(13)
        label.textColor = Theme.quiet
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8)
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

// The grid for ONE folder. Navigation + toolbar live in SwiftUI; this renders the
// folder's entries in 3 sections (Folders / Skills / Off Skills), handles
// drag/drop/reorder + per-tile menus, and reports clicks.
final class GridViewController: NSViewController, NSCollectionViewDataSource,
                                NSCollectionViewDelegate, NSCollectionViewDelegateFlowLayout {
    let model: SkelfModel
    var folderId: String
    var onOpenSkill: ((String) -> Void)?
    var onOpenFolder: ((String) -> Void)?

    private var sections: [(title: String?, items: [GridEntry])] = []
    private var query = ""
    private var lastToken = -1

    // On-device AI search state (Foundation Models). `aiRanked` caches the model's ranking
    // for the current query so buildEntries can render it without re-invoking the model;
    // `rankTask` is the in-flight request, cancelled when the query changes.
    private var aiRanked: (query: String, ids: [String])?
    private var pendingRankQuery: String?
    private var rankTask: Task<Void, Never>?

    private let collectionView = GridCollectionView()
    private let gridScroll = NSScrollView()
    private let skillItemID = NSUserInterfaceItemIdentifier("SkillGridItem")
    private let folderItemID = NSUserInterfaceItemIdentifier("FolderGridItem")

    // Empty-state overlay (search has no matches, an empty Favorites/folder, or no skills yet).
    // A SwiftUI view hosted over the collection view; hidden when there's content.
    private let emptyHost = NSHostingView(rootView: GridEmptyState(kind: nil))

    init(model: SkelfModel, folderId: String) {
        self.model = model
        self.folderId = folderId
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 520))
        gridScroll.translatesAutoresizingMaskIntoConstraints = false
        gridScroll.hasVerticalScroller = true
        gridScroll.borderType = .noBorder
        gridScroll.drawsBackground = false
        root.addSubview(gridScroll)

        let layout = CardFlowLayout()
        layout.titled = { [weak self] s in self.map { s < $0.sections.count && $0.sections[s].title != nil } ?? false }
        collectionView.collectionViewLayout = layout
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.isSelectable = true
        collectionView.allowsEmptySelection = true
        collectionView.backgroundColors = [.clear]
        collectionView.register(SkillGridItem.self, forItemWithIdentifier: skillItemID)
        collectionView.register(FolderGridItem.self, forItemWithIdentifier: folderItemID)
        collectionView.register(SectionHeaderView.self,
                                forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
                                withIdentifier: SectionHeaderView.id)
        collectionView.onPlaced = { [weak self, weak layout] in if let layout { self?.cardsPlaced(layout) } }
        collectionView.onHold = { [weak self] in self?.hold($0) }
        collectionView.onActivate = { [weak self] ip in self?.activate(ip) }
        gridScroll.documentView = collectionView

        // Positioned with an autoresizing mask (NOT Auto Layout): the SwiftUI host measures this
        // controller's view to size the window, and a constraint-pinned NSHostingView here would
        // corrupt that measurement (collapsing the window and the grid). An autoresizing-mask
        // overlay tracks the size without contributing to the fitting-size computation.
        emptyHost.translatesAutoresizingMaskIntoConstraints = true
        emptyHost.sizingOptions = []      // don't feed SwiftUI's size back into Auto Layout
        emptyHost.safeAreaRegions = []    // the middle of the whole window, toolbar included
        emptyHost.frame = root.bounds
        emptyHost.autoresizingMask = [.width, .height]
        NSLayoutConstraint.activate([
            gridScroll.topAnchor.constraint(equalTo: root.topAnchor),
            gridScroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            gridScroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            gridScroll.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])
        view = root
    }

    // Cards that display within this window after a folder/skill opens get a staggered
    // ease-out entrance (set fresh per pushed GridViewController, so it fires on open, not on
    // every search/reload of an existing screen).
    private var entranceDeadline = Date.distantPast
    override func viewDidLoad() {
        super.viewDidLoad()
        // Straight from the onboarding the cards arrive in a way of their own.
        isArriving = model.isArriving && !AppSettings.shared.reduceMotion
        model.isArriving = false
        if isArriving { collectionView.alphaValue = 0 } else { entranceDeadline = Date().addingTimeInterval(0.5) }
        reload()
        gridScroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled),
                                               name: NSView.boundsDidChangeNotification, object: gridScroll.contentView)
    }

    /// What of the toolbar shows: all of it at the top of the page, nothing on the way down, and on
    /// the way back up the buttons, which have glass of their own to stand on.
    enum Bar { case all, buttons, none }
    var onBar: ((Bar) -> Void)?
    private var bar = Bar.all { didSet { if bar != oldValue { onBar?(bar) } } }
    private var turnedAt: CGFloat = 0                        // how far down the page last turned around

    @objc private func scrolled() {
        guard !isKeepingPlace else { return }
        if !collectionView.inLiveResize { notePlace() }
        let clip = gridScroll.contentView, insets = gridScroll.contentInsets
        // Not past either end, where the page only gives and springs back.
        let most = max(0, collectionView.frame.height - clip.bounds.height + insets.top + insets.bottom)
        let down = min(max(0, clip.bounds.minY + insets.top), most)
        if down < 4 {
            bar = .all
            turnedAt = 0
        } else if bar != .none {
            turnedAt = min(turnedAt, down)
            if bar == .all || down > turnedAt + 8 { bar = .none; turnedAt = down }
        } else {
            turnedAt = max(turnedAt, down)
            if down < turnedAt - 24 { bar = .buttons; turnedAt = down }
        }
    }

    private var isArriving = false
    private var hasOpened = false                            // the window takes a few sizes on its way to its own
    override func viewDidAppear() {
        super.viewDidAppear()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.hasOpened = true }
        guard isArriving else { return }
        isArriving = false
        DispatchQueue.main.async { [self] in
            view.layoutSubtreeIfNeeded()
            collectionView.alphaValue = 1
            let cards = collectionView.visibleItems().map(\.view)
            if let page = collectionView.layer { Arrival.run(cards, on: page, seen: gridScroll.contentView.bounds) }
        }
    }

    func collectionView(_ cv: NSCollectionView, willDisplay item: NSCollectionViewItem,
                        forRepresentedObjectAt indexPath: IndexPath) {
        if let card = item.view as? CardRootView {
            card.settle()
            card.hold(cv.inLiveResize && !AppSettings.shared.reduceMotion, animated: false)
        }
        guard Date() < entranceDeadline, !AppSettings.shared.reduceMotion,
              let l = item.view.layer, l.bounds.width > 1 else { return }
        let delay = min(Double(indexPath.item), 11) * 0.028           // ≤ 50ms/item; capped total
        let start = CATransform3DTranslate(centerScale(l, 0.95), 0, 14, 0)
        let tA = CABasicAnimation(keyPath: "transform"); tA.fromValue = start; tA.toValue = CATransform3DIdentity
        let oA = CABasicAnimation(keyPath: "opacity"); oA.fromValue = 0; oA.toValue = 1
        for a in [tA, oA] {
            a.duration = 0.36
            a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            a.beginTime = CACurrentMediaTime() + delay
            a.fillMode = .backwards                                    // hold hidden until the stagger delay
        }
        l.transform = CATransform3DIdentity; l.opacity = 1            // resting state (safe if interrupted)
        l.add(tA, forKey: "entranceT"); l.add(oA, forKey: "entranceO")
    }

    // Cards are portrait and the column count flows with the window width. CardFlowLayout
    // computes item frames from the live clip width, so re-invalidate when that changes
    // (the SwiftUI host's initial tiny measurement pass means the first layout can land at
    // the wrong width otherwise).
    private var lastViewportW: CGFloat = 0
    override func viewDidLayout() {
        super.viewDidLayout()
        let w = gridScroll.contentView.bounds.width
        if abs(w - lastViewportW) > 0.5 {
            lastViewportW = w
            collectionView.collectionViewLayout?.invalidateLayout()
        }
    }

    private func cardsPlaced(_ layout: CardFlowLayout) {
        let scrolled = keepPlace(layout)
        guard let before = layout.takeBefore(), hasOpened, view.window != nil, !AppSettings.shared.reduceMotion else { return }
        // How far into its rows a card is, which begin again after a title.
        func place(_ ip: IndexPath) -> Int {
            var count = ip.item, section = ip.section
            while section > 0, !layout.titled(section) {
                section -= 1
                count += collectionView.numberOfItems(inSection: section)
            }
            return count
        }
        let fewer = before.columns - layout.columns
        var moves = collectionView.visibleItems().compactMap { item -> Reflow.Move? in
            // Told by the layout, as the cards just outside the window are only put in place later.
            guard let ip = collectionView.indexPath(for: item), let from = before.cards[ip],
                  let to = layout.layoutAttributesForItem(at: ip)?.frame else { return nil }
            let card = place(ip), was = card / before.columns, now = card / layout.columns
            return .init(view: item.view, from: from, to: to, newRow: was == now ? nil : (out: was * fewer, in: now * fewer))
        }
        let title = NSCollectionView.elementKindSectionHeader
        for ip in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: title) {
            guard let view = collectionView.supplementaryView(forElementKind: title, at: ip), let from = before.titles[ip] else { continue }
            moves.append(.init(view: view, from: NSRect(origin: from.origin, size: view.frame.size), to: view.frame, newRow: nil))
        }
        Reflow.run(moves, scrolled: scrolled)
    }

    /// The card at the top of the window, and how much of it has gone past the top. It stays there
    /// while the window is resized, instead of the page running away under the pointer.
    private var place: (card: IndexPath, part: CGFloat)?
    private var placedWidth: CGFloat = 0
    private var isKeepingPlace = false
    private func notePlace() {
        let top = gridScroll.contentView.bounds.minY + gridScroll.contentInsets.top
        guard top > 4, let layout = collectionView.collectionViewLayout else { return place = nil }
        let seen = NSRect(x: 0, y: top, width: collectionView.bounds.width, height: 1)
        let first = collectionView.indexPathsForVisibleItems().compactMap { layout.layoutAttributesForItem(at: $0) }
            .filter { $0.frame.maxY > seen.minY }.min { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
        place = first.flatMap { card in card.indexPath.map { ($0, (top - card.frame.minY) / max(card.frame.height, 1)) } }
    }
    /// Returns how far the page had to be scrolled for it.
    private func keepPlace(_ layout: CardFlowLayout) -> CGFloat {
        let clip = gridScroll.contentView, width = clip.bounds.width
        guard abs(width - placedWidth) > 0.1 else { return 0 }
        placedWidth = width
        guard let place, place.card.section < collectionView.numberOfSections, place.card.item < collectionView.numberOfItems(inSection: place.card.section),
              let card = layout.layoutAttributesForItem(at: place.card) else { return 0 }
        let insets = gridScroll.contentInsets, from = clip.bounds.minY
        let most = max(-insets.top, layout.collectionViewContentSize.height - clip.bounds.height + insets.bottom)
        isKeepingPlace = true
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(most, card.frame.minY + place.part * card.frame.height - insets.top)))
        gridScroll.reflectScrolledClipView(clip)
        isKeepingPlace = false
        return clip.bounds.minY - from
    }

    private func hold(_ on: Bool) {
        CardSizer.shared.isHeld = on
        guard !AppSettings.shared.reduceMotion, let window = view.window else { return }
        // The edge that's being pulled is the one the pointer is at.
        let pointer = window.mouseLocationOutsideOfEventStream, width = max(view.bounds.width, 1)
        let fromRight = pointer.x > width / 2
        for item in collectionView.visibleItems() {
            guard let card = item.view as? CardRootView else { continue }
            let far = (fromRight ? width - card.frame.midX : card.frame.midX) / width
            card.hold(on, after: on ? 0 : Double(min(max(far, 0), 1)) * 0.1)
        }
    }

    /// Called by the SwiftUI host whenever search / data changes. (CardFlowLayout
    /// handles responsive resizing itself, live, via shouldInvalidateLayout.)
    private var lastFavToken = -1
    func apply(query: String, token: Int, favToken: Int) {
        let favChanged = favToken != lastFavToken
        // A favorite toggle must REBUILD when the favorites set is what's on screen — the
        // home grid (its Favorites count card) or the Favorites folder itself — but only
        // needs a light in-place star refresh inside ordinary folders.
        let favNeedsRebuild = favChanged && (folderId == favoritesFolderId || folderId == model.folders.rootId)
        let rebuild = query != self.query || token != lastToken || favNeedsRebuild
        let searched = query != self.query
        if searched {                   // a new search invalidates any in-flight / cached AI ranking
            aiRanked = nil; pendingRankQuery = nil
            rankTask?.cancel(); rankTask = nil
            if SkillFinder.shared.isAvailable && !query.isEmpty { SkillFinder.shared.prewarm() }
        }
        self.query = query; lastToken = token; lastFavToken = favToken
        guard isViewLoaded else { return }
        if rebuild { reload() } else if favChanged { refreshFavorites() }
        if searched {                                        // what was found starts at the top
            gridScroll.contentView.scroll(to: NSPoint(x: 0, y: -gridScroll.contentInsets.top))
            gridScroll.reflectScrolledClipView(gridScroll.contentView)
        }
    }

    // Clear any hover tip first: reloadData() tears down items without firing mouseExited,
    // so a tip for a card that's about to vanish could otherwise stay stuck on screen.
    func reload() { buildEntries(); collectionView.reloadData(); updateEmptyState() }

    /// Show the matching empty state when a screen lists nothing; hide it once there's content.
    private func updateEmptyState() {
        guard sections.isEmpty else {
            // Out of the window altogether: a hidden SwiftUI view still takes part in every resize.
            if emptyHost.superview != nil { emptyHost.removeFromSuperview(); emptyHost.rootView = GridEmptyState(kind: nil) }
            return
        }
        let q = query.trimmingCharacters(in: .whitespaces)
        let kind: EmptyKind
        if !q.isEmpty {
            // Still waiting on the on-device AI ranking? Show "Searching…" rather than flash "no results".
            kind = pendingRankQuery != nil ? .searching(q) : .searchNoResults(q)
        } else if folderId == favoritesFolderId {
            kind = .noFavorites
        } else if model.store.skills.isEmpty {
            kind = .noSkills
        } else {
            kind = .emptyFolder
        }
        emptyHost.rootView = GridEmptyState(kind: kind)
        guard emptyHost.superview == nil else { return }
        emptyHost.frame = view.bounds
        view.addSubview(emptyHost)        // centers its content over the (empty) grid
    }

    /// Update only the favorite stars on visible cards — no reorder, no reload (so the
    /// card that was just tapped keeps its in-place pop animation).
    func refreshFavorites() {
        guard isViewLoaded else { return }
        for case let item as SkillGridItem in collectionView.visibleItems() {
            item.setFavorite(model.favorites.isFavorite(item.skillId), animated: false)
        }
    }

    private func skillMatches(_ s: Skill, _ q: String) -> Bool {
        q.isEmpty || s.matches(q)
    }

    private func buildEntries() {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()

        // GLOBAL SEARCH — any non-empty query searches the WHOLE library (every folder and
        // every skill across the tree), no matter which screen it was typed on, so it always
        // gets you to what you're looking for. Folders open; skills open their detail. This
        // wins over the per-folder / Favorites scoping below.
        if !q.isEmpty {
            let foundFolders = model.folders.allFolders().filter { $0.name.lowercased().contains(q) }
            var matched = model.store.skills.filter { skillMatches($0, q) }

            // On-device AI fallback: when a literal substring search finds little but the
            // query reads like a task ("my emails go to spam"), let Foundation Models rank
            // the skills that actually fit. Purely additive — when the model is unavailable
            // or hasn't answered yet, the substring results below are shown unchanged.
            let rawQuery = query.trimmingCharacters(in: .whitespaces)
            if SkillFinder.shared.isAvailable, Self.looksLikeNaturalLanguage(rawQuery), matched.count <= 2 {
                if let ranked = aiRanked, ranked.query == q {
                    let byId = Dictionary(model.store.skills.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                    let aiSkills = ranked.ids.compactMap { byId[$0] }
                    let aiIds = Set(ranked.ids)
                    matched = aiSkills + matched.filter { !aiIds.contains($0.id) }   // AI order first
                } else {
                    startAIRank(for: q, rawQuery: rawQuery)   // kick off; show substring results meanwhile
                }
            }

            let on = matched.filter { $0.enabled }, off = matched.filter { !$0.enabled }
            var s: [(title: String?, items: [GridEntry])] = []
            if !foundFolders.isEmpty { s.append((nil, foundFolders.map { .folder($0) })) }
            if !on.isEmpty { s.append((nil, on.map { .skill($0) })) }
            if !off.isEmpty { s.append(("Off", off.map { .skill($0) })) }
            sections = s
            return
        }

        // The virtual Favorites folder: every favorited skill, wherever it lives.
        if folderId == favoritesFolderId {
            let favs = model.store.skills.filter { model.favorites.isFavorite($0.id) && skillMatches($0, q) }
            var s: [(title: String?, items: [GridEntry])] = []
            let on = favs.filter { $0.enabled }, off = favs.filter { !$0.enabled }
            if !on.isEmpty { s.append((nil, on.map { .skill($0) })) }
            if !off.isEmpty { s.append(("Off", off.map { .skill($0) })) }
            sections = s
            return
        }

        let folders = model.folders.childFolders(of: folderId).filter { q.isEmpty || $0.name.lowercased().contains(q) }
        let here = model.folders.skillIds(in: folderId).compactMap { id in model.store.skills.first { $0.id == id } }
        let skills = here.filter { $0.enabled && skillMatches($0, q) }     // stored order; favoriting never reorders
        let off = here.filter { !$0.enabled && skillMatches($0, q) }
        var folderEntries: [GridEntry] = folders.map { .folder($0) }
        // Pin the special Favorites folder first on the home grid (not while searching), once
        // there's a favorite to put in it.
        let favCount = model.store.skills.filter { model.favorites.isFavorite($0.id) }.count
        if folderId == model.folders.rootId && q.isEmpty && favCount > 0 {
            folderEntries.insert(.favorites(favCount), at: 0)
        }
        var s: [(title: String?, items: [GridEntry])] = []
        if !folderEntries.isEmpty { s.append((nil, folderEntries)) }
        if !skills.isEmpty { s.append((nil, skills.map { .skill($0) })) }
        if !off.isEmpty { s.append(("Off", off.map { .skill($0) })) }
        sections = s
    }

    // A query is "natural language" (worth an AI pass) once it's more than one word — a
    // bare token like "auth" stays a fast literal lookup.
    private static func looksLikeNaturalLanguage(_ s: String) -> Bool {
        s.split(separator: " ").count >= 2
    }

    /// Ask the on-device model to rank skills for `q`; on success, cache the ranking and
    /// reload so buildEntries renders it. One request in flight at a time; a query change
    /// cancels it (see apply). Any failure leaves the substring results untouched.
    private func startAIRank(for q: String, rawQuery: String) {
        guard pendingRankQuery != q else { return }
        pendingRankQuery = q
        rankTask?.cancel()
        let candidates = model.store.skills
        rankTask = Task { @MainActor [weak self] in
            let ids = await SkillFinder.shared.rank(query: rawQuery, candidates: candidates)
            guard let self = self, !Task.isCancelled else { return }
            self.pendingRankQuery = nil
            // Only apply if the user is still on this exact query.
            guard let ids = ids, self.query.trimmingCharacters(in: .whitespaces).lowercased() == q else { return }
            self.aiRanked = (q, ids)
            self.reload()
        }
    }

    private func entry(at ip: IndexPath) -> GridEntry? {
        guard ip.section < sections.count, ip.item < sections[ip.section].items.count else { return nil }
        return sections[ip.section].items[ip.item]
    }

    private func activate(_ ip: IndexPath) {
        switch entry(at: ip) {
        case .folder(let n): (collectionView.item(at: ip) as? FolderGridItem)?.pressPop(); onOpenFolder?(n.id)
        case .favorites: (collectionView.item(at: ip) as? FolderGridItem)?.pressPop(); onOpenFolder?(favoritesFolderId)
        case .skill(let s): (collectionView.item(at: ip) as? SkillGridItem)?.pressPop(); onOpenSkill?(s.id)
        case .none: break
        }
        collectionView.deselectAll(nil)
    }

    // --- collection data ---
    func numberOfSections(in cv: NSCollectionView) -> Int { sections.count }
    func collectionView(_ cv: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        section < sections.count ? sections[section].items.count : 0
    }

    func collectionView(_ cv: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
                        at indexPath: IndexPath) -> NSView {
        let v = cv.makeSupplementaryView(ofKind: kind, withIdentifier: SectionHeaderView.id, for: indexPath)
        if let h = v as? SectionHeaderView, indexPath.section < sections.count {
            h.label.stringValue = sections[indexPath.section].title ?? ""
        }
        return v
    }
    func collectionView(_ cv: NSCollectionView, layout: NSCollectionViewLayout,
                        referenceSizeForHeaderInSection section: Int) -> NSSize {
        NSSize(width: cv.bounds.width, height: 30)
    }

    func collectionView(_ cv: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        switch entry(at: indexPath) {
        case .favorites:
            let item = cv.makeItem(withIdentifier: folderItemID, for: indexPath)
            (item as? FolderGridItem)?.configureFavorites(model.store.skills.filter { model.favorites.isFavorite($0.id) })
            item.view.menu = nil
            return item
        case .folder(let node):
            let item = cv.makeItem(withIdentifier: folderItemID, for: indexPath)
            if let folder = item as? FolderGridItem {
                // custom folders get a mosaic of their (up to 4) skills' art
                let mosaicSkills = node.autoCreator == nil
                    ? node.skills.prefix(4).compactMap { id in model.store.skills.first { $0.id == id } }
                    : []
                folder.configure(node, inMenuBar: model.folders.showsInMenuBar(node.id), mosaicSkills: mosaicSkills)
                folder.onMenu = { [weak self] anchor in
                    guard let self = self else { return }
                    self.popMenu(self.folderMenu(node), at: anchor)
                }
            }
            item.view.menu = folderMenu(node)
            return item
        case .skill(let skill):
            let item = cv.makeItem(withIdentifier: skillItemID, for: indexPath)
            if let grid = item as? SkillGridItem {
                grid.configure(skill, isFavorite: model.favorites.isFavorite(skill.id))
                grid.onToggleFavorite = { [weak self] in self?.model.favorites.toggle(skill.id) }
                grid.onCopy = { [weak self] in self?.model.copySkill(skill) }
                grid.onMenu = { [weak self] anchor in
                    guard let self = self else { return }
                    self.popMenu(self.skillMenu(skill), at: anchor)
                }
            }
            item.view.menu = skillMenu(skill)
            return item
        case .none:
            return cv.makeItem(withIdentifier: skillItemID, for: indexPath)
        }
    }

    private func popMenu(_ menu: NSMenu, at anchor: NSView) {
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 2), in: anchor)
    }

    // --- per-tile context menus ---
    private func simpleItem(_ title: String, _ handler: @escaping () -> Void) -> NSMenuItem {
        ClosureMenuItem(title: title, handler: handler)
    }

    private func skillMenu(_ skill: Skill) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(simpleItem("Open") { [weak self] in self?.onOpenSkill?(skill.id) })
        menu.addItem(simpleItem("Copy Slash Command") { [weak self] in self?.model.copySkill(skill) })
        menu.addItem(.separator())
        let fav = model.favorites.isFavorite(skill.id)
        menu.addItem(simpleItem(fav ? "Unfavorite" : "Favorite") { [weak self] in self?.model.favorites.toggle(skill.id) })
        menu.addItem(.separator())
        let moveItem = NSMenuItem(title: "Move to Folder", action: nil, keyEquivalent: "")
        moveItem.submenu = folderPickerMenu(model.folders) { [weak self] target in
            guard let self = self else { return }
            self.model.folders.moveSkill(skill.id, from: self.folderId, to: target); Sound.play(.move)
        }
        menu.addItem(moveItem)
        let copyItem = NSMenuItem(title: "Copy to Folder", action: nil, keyEquivalent: "")
        copyItem.submenu = folderPickerMenu(model.folders) { [weak self] target in
            self?.model.folders.copySkill(skill.id, to: target); Sound.play(.move)
        }
        menu.addItem(copyItem)
        menu.addItem(.separator())
        menu.addItem(simpleItem("Cut") { [weak self] in self?.setSkillClip(skill, cut: true) })
        menu.addItem(simpleItem("Copy") { [weak self] in self?.setSkillClip(skill, cut: false) })
        if folderId != model.folders.rootId {
            menu.addItem(.separator())
            menu.addItem(simpleItem("Remove from “\(model.folderName(folderId))”") { [weak self] in
                guard let self = self else { return }
                self.model.folders.moveSkill(skill.id, from: self.folderId, to: self.model.folders.rootId)
            })
        }
        if let removal = skill.removal {
            menu.addItem(.separator())
            menu.addItem(simpleItem(removal.title + "…") { [weak self] in self?.model.deleteSkill(skill) })
        }
        return menu
    }

    private func folderMenu(_ node: FolderStore.Node) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(simpleItem("Open") { [weak self] in self?.onOpenFolder?(node.id) })
        menu.addItem(simpleItem("Rename…") { [weak self] in
            promptForText(title: "Rename folder", default: node.name) { self?.model.folders.rename(node.id, to: $0) }
        })
        menu.addItem(simpleItem("New Folder Inside…") { [weak self] in
            promptForText(title: "New folder name", default: "New Folder") { self?.model.folders.createFolder(name: $0, in: node.id) }
        })
        menu.addItem(.separator())
        let inBar = model.folders.showsInMenuBar(node.id)
        let barItem = simpleItem(inBar ? "Remove from Menu Bar" : "Add to Menu Bar") { [weak self] in
            self?.model.folders.setShowInMenuBar(node.id, !inBar)
        }
        if inBar { barItem.state = .on }
        menu.addItem(barItem)
        menu.addItem(.separator())
        menu.addItem(simpleItem("Cut") { [weak self] in self?.setFolderClip(node) })
        menu.addItem(.separator())
        menu.addItem(simpleItem("Delete Folder") { [weak self] in self?.confirmDeleteFolder(node) })
        return menu
    }

    private func setSkillClip(_ skill: Skill, cut: Bool) {
        model.clip = SkelfModel.Clip(id: skill.id, isFolder: false, cut: cut, source: folderId, name: skill.name)
    }
    private func setFolderClip(_ node: FolderStore.Node) {
        model.clip = SkelfModel.Clip(id: node.id, isFolder: true, cut: true, source: node.parent ?? model.folders.rootId, name: node.name)
    }

    private func confirmDeleteFolder(_ n: FolderStore.Node) {
        let count = n.folders.count + n.skills.count
        if count > 0 {
            let a = NSAlert()
            a.messageText = "Delete “\(n.name)”?"
            let items = [(n.skills.count, "skill"), (n.folders.count, "folder")].filter { $0.0 > 0 }
                .map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }.joined(separator: " and ")
            a.informativeText = "Its \(items) \(count == 1 ? "moves" : "move") to “\(model.folderName(n.parent ?? model.folders.rootId))”. No skills are deleted.".withoutOrphans
                // autoCategorize runs on every reload, and groups what sits at the top level again.
                + ((n.parent == model.folders.rootId ? n.autoCreator : nil).map {
                    "\n\nSkelf groups skills by creator, so a “\($0)” folder comes back the next time it loads your skills."
                } ?? "")
            a.addButton(withTitle: "Delete Folder")
            a.addButton(withTitle: "Cancel")
            if a.runModal() != .alertFirstButtonReturn { return }
        }
        model.folders.deleteFolder(n.id)
    }
}

// MARK: - SwiftUI navigation shell (Liquid Glass navigation + toolbars, macOS 26)
