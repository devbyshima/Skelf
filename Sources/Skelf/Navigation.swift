// SwiftUI navigation shell: routes, the observable model, Settings, screens, and AppKit representables.

import AppKit
import SwiftUI
import Observation
import QuartzCore
import CoreServices
import ServiceManagement
import Carbon.HIToolbox

enum Route: Hashable {
    case folder(String)
    case skill(String)
}

@Observable
final class SkelfModel {
    @ObservationIgnored let store: SkillStore
    @ObservationIgnored let favorites: Favorites
    @ObservationIgnored let folders: FolderStore
    @ObservationIgnored let copySkill: (Skill) -> Void
    @ObservationIgnored let deleteSkill: (Skill) -> Void

    var path: [Route] = []
    var reloadToken = 0
    var favoritesToken = 0      // bumped on favorite changes only (no destructive grid reload)

    /// The onboarding stands in the window in place of the grid.
    var isOnboarding = false
    /// The onboarding has just ended: the grid that comes up next lets its cards arrive.
    @ObservationIgnored var isArriving = false

    struct Clip { let id: String; let isFolder: Bool; let cut: Bool; let source: String; let name: String }
    var clip: Clip?

    init(store: SkillStore, favorites: Favorites, folders: FolderStore,
         copySkill: @escaping (Skill) -> Void, deleteSkill: @escaping (Skill) -> Void) {
        self.store = store
        self.favorites = favorites
        self.folders = folders
        self.copySkill = copySkill
        self.deleteSkill = deleteSkill
    }

    func bumpReload() { reloadToken &+= 1 }
    func bumpFavorites() { favoritesToken &+= 1 }
    func skill(_ id: String) -> Skill? { store.skills.first { $0.id == id } }
    func folderName(_ id: String) -> String {
        id == favoritesFolderId ? "Favorites" : (folders.node(id)?.name ?? "Folder")
    }

    /// The folder currently on screen (the deepest `.folder` route), or root. Used by the
    /// File ▸ New Folder menu so a new folder lands where the user is looking.
    var currentFolderId: String {
        for route in path.reversed() { if case .folder(let id) = route { return id } }
        return folders.rootId
    }

    func openSkill(_ id: String) {
        guard skill(id) != nil else { return }
        isOnboarding = false
        path = [.skill(id)]
    }
    func enterFolder(_ id: String) {
        isOnboarding = false
        if id == favoritesFolderId { path = [.folder(favoritesFolderId)]; return }
        guard folders.node(id) != nil else { return }
        path = folders.path(to: id).map { $0.id }.filter { $0 != folders.rootId }.map { Route.folder($0) }
    }

    func newFolder(in parent: String) {
        promptForText(title: "New folder name", default: "New Folder") { [weak self] name in
            self?.folders.createFolder(name: name, in: parent)
        }
    }

    func pasteInto(_ folderId: String) {
        guard let c = clip else { return }
        if c.isFolder { folders.moveFolder(c.id, to: folderId); clip = nil } else if c.cut { folders.moveSkill(c.id, from: c.source, to: folderId); clip = nil } else { folders.copySkill(c.id, to: folderId) }   // keep clip for multi-paste
        Sound.play(.move)
    }
}

struct SkelfRootView: View {
    @Bindable var model: SkelfModel
    var body: some View {
        if model.isOnboarding {
            OnboardingView(model: model) {
                Onboarding.finish()
                model.isArriving = true
                withAnimation(.flow) { model.isOnboarding = false }
            }
            .frame(minWidth: 680, minHeight: 460)
            .transition(.opacity)
        } else {
            shelf.transition(.opacity)
        }
    }

    private var shelf: some View {
        NavigationStack(path: $model.path) {
            FolderScreen(model: model, folderId: model.folders.rootId)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .folder(let id): FolderScreen(model: model, folderId: id)
                    case .skill(let id): SkillDetailScreen(model: model, skillId: id)
                    }
                }
        }
        // The hosted AppKit grid can momentarily report a tiny fitting size during a
        // reload; without a floor the hosting controller shrinks the whole window to it.
        .frame(minWidth: 680, minHeight: 460)
    }
}

struct FolderScreen: View {
    let model: SkelfModel
    let folderId: String
    @State private var query = ""
    @State private var bar = GridViewController.Bar.all

    var body: some View {
        let token = model.reloadToken
        let favTok = model.favoritesToken
        GridRepresentable(model: model, folderId: folderId, query: query, token: token, favToken: favTok,
                          onOpenSkill: { model.path.append(.skill($0)) },
                          onOpenFolder: { model.path.append(.folder($0)) },
                          onBar: { bar in
                              // Leaving is quick, so nothing is left lying over the cards.
                              withAnimation(bar == .none && Animation.flow != nil ? .easeOut(duration: 0.16) : .flow) { self.bar = bar }
                          })
            .ignoresSafeArea(.container, edges: .top)        // the cards scroll on under the toolbar
            .navigationTitle(folderId == model.folders.rootId ? "Skelf" : model.folderName(folderId))
            .toolbar(removing: .title)                       // the page's name is set in Skelf's own type
            .navigationBarBackButtonHidden(true)             // and its Back button goes with the rest
            .toolbar {
                if folderId != model.folders.rootId {
                    ToolbarItem(placement: .navigation) {
                        BackDrop(shown: bar != .none) { if !model.path.isEmpty { model.path.removeLast() } }
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
                ToolbarItem(placement: .principal) {
                    Group {
                        if folderId == model.folders.rootId {
                            SkelfName()
                        } else {
                            Text(model.folderName(folderId)).font(.skelf(17, .bold)).lineLimit(1)
                        }
                    }
                    .foregroundStyle(Color.ink)
                    .frame(maxWidth: 320)
                    .blur(radius: bar == .all ? 0 : 6)
                    .opacity(bar == .all ? 1 : 0)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarSpacer(.flexible)                     // everything sits at the trailing edge
                // New Folder (⌘N) and Settings (⌘,) live in the menu bar. The virtual Favorites folder
                // can't hold pasted items.
                ToolbarItem {
                    FolderControls(query: $query, hidden: bar == .none, pasteName: folderId == favoritesFolderId ? nil : model.clip?.name,
                                   paste: { model.pasteInto(folderId) })
                }
                .sharedBackgroundVisibility(.hidden)         // they bring their own glass
            }
    }
}

/// The mark and the name, as the first page has them on top.
struct SkelfName: View {
    var body: some View {
        HStack(spacing: 8) {
            SkelfMark()
            Text("Skelf").font(.skelf(17, .bold)).foregroundStyle(Color.ink)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Back, as a drop of glass that leaves and returns with the rest of the toolbar.
struct BackDrop: View {
    let shown: Bool
    let action: () -> Void

    var body: some View {
        GlassEffectContainer {
            if shown {
                Button(action: action) {
                    Image(icon: .back, 15).frame(width: 36, height: 36).contentShape(.circle)
                }
                .buttonStyle(.plain)
                .help("Back")
                .accessibilityLabel("Back")
                .glassEffect(.regular.interactive(), in: .circle)
                .glassEffectTransition(.materialize)
            }
        }
        .frame(width: 36, height: 36)
        .background {
            Button("Back", action: action).keyboardShortcut("[").opacity(0).accessibilityHidden(true)
        }
    }
}

/// What stands at the end of the toolbar: Paste, only while something is cut or copied, and Search.
///
/// Search is a drop of glass with an icon in it until it's clicked (or ⌘F). Then the drop stretches
/// into a field and lets a smaller one go, the button that closes it again. Left empty, or on
/// Escape, they flow back together. The item keeps the width of the open field the whole time: a
/// toolbar doesn't animate an item that grows, it jumps.
///
/// `hidden` takes them away while the page scrolls down, but not a search that is under way.
struct FolderControls: View {
    @Binding var query: String
    let hidden: Bool
    let pasteName: String?
    let paste: () -> Void
    @State private var open = false
    @State private var focus = 0                             // counted up to put the cursor in the field
    @Namespace private var glass

    private static let drop: CGFloat = 36, field: CGFloat = 184, gap: CGFloat = 8
    private static let width = drop + gap + field + gap + drop
    private var shown: Bool { open || !query.isEmpty }

    var body: some View {
        GlassEffectContainer(spacing: Self.gap) {            // closer than this and two drops touch
            HStack(spacing: Self.gap) {
                if let pasteName, !hidden || shown {
                    drop(.paste, "Paste \(pasteName)", id: "paste", action: paste)
                }
                if !hidden || shown {
                    search
                }
                if shown {
                    drop(.cross, "Close Search", id: "close", action: hide)
                }
            }
            .frame(width: Self.width, height: Self.drop, alignment: .trailing)
        }
        .buttonStyle(.plain)
        .background {                                        // ⌘F works while the button is away, too
            Button("Search", action: show).keyboardShortcut("f").opacity(0).accessibilityHidden(true)
        }
        .animation(.flow, value: pasteName)
    }

    private var search: some View {
        HStack(spacing: 0) {
            Button(action: show) {
                Image(icon: .search, 14).frame(width: Self.drop, height: Self.drop).contentShape(.circle)
            }
            .help("Search (⌘F)")
            .accessibilityLabel("Search")
            if shown {
                SearchInput(query: $query, focus: focus, onLeave: { if query.isEmpty { hide() } }, onCancel: hide)
                    .frame(width: Self.field - Self.drop - 12)
                    .transition(.opacity)
            }
        }
        .frame(minWidth: Self.drop, maxWidth: shown ? Self.field : Self.drop, alignment: .leading)
        .frame(height: Self.drop)
        .clipShape(.capsule)
        .glassEffect(.regular.interactive(), in: .capsule)
        .glassEffectID("search", in: glass)
        .glassEffectTransition(.materialize)
    }

    private func drop(_ icon: Icon, _ name: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(icon: icon, 14).frame(width: Self.drop, height: Self.drop).contentShape(.circle)
        }
        .help(name)
        .accessibilityLabel(name)
        .glassEffect(.regular.interactive(), in: .circle)
        .glassEffectID(id, in: glass)
        .glassEffectTransition(.matchedGeometry)
    }

    private func show() {
        withAnimation(.flow) { open = true }
        focus += 1
    }
    private func hide() {
        withAnimation(.flow) {
            query = ""
            open = false
        }
    }
}

/// The field itself. AppKit's, as SwiftUI's focus doesn't reach into a window's toolbar.
struct SearchInput: NSViewRepresentable {
    @Binding var query: String
    let focus: Int
    /// Takes the cursor as soon as it's there, even with something already typed.
    var eager = false
    let onLeave: () -> Void
    let onCancel: () -> Void

    final class Field: NSTextField {
        var eager = false
        // It has just been asked for, so the cursor goes straight into it.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                if let self, self.eager || self.stringValue.isEmpty { self.takeCursor() }
            }
        }
        /// Asking twice would end the editing that has just begun.
        func takeCursor() {
            guard currentEditor() == nil else { return }
            window?.makeFirstResponder(self)                 // which selects all of it
            currentEditor()?.selectedRange = NSRange(location: (stringValue as NSString).length, length: 0)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SearchInput
        var focus: Int
        init(_ parent: SearchInput) { self.parent = parent; focus = parent.focus }

        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? NSTextField else { return }
            parent.query = field.stringValue
        }
        // The toolbar may take the field out and put it back while it grows, so look again after that.
        func controlTextDidEndEditing(_ note: Notification) {
            let field = note.object as? NSTextField
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                if field?.currentEditor() == nil { self?.parent.onLeave() }
            }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
            parent.onCancel()
            return true
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.eager = eager
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .skelf(13)
        field.textColor = Theme.ink
        field.placeholderString = "Search"
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.stringValue = query
        field.delegate = context.coordinator
        return field
    }
    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != query { field.stringValue = query }
        if context.coordinator.focus != focus {
            context.coordinator.focus = focus
            DispatchQueue.main.async { field.takeCursor() }
        }
    }
}

struct SkillDetailScreen: View {
    let model: SkelfModel
    let skillId: String
    @State private var copied = false

    var body: some View {
        let token = model.reloadToken
        let favTok = model.favoritesToken
        let fav = model.favorites.isFavorite(skillId)
        DetailRepresentable(model: model, skillId: skillId, token: token, favToken: favTok)
            .ignoresSafeArea(edges: .top)                    // banner fills under the transparent toolbar
            .navigationTitle("")
            .navigationBarBackButtonHidden(true)
            // The topbar is back, but transparent — its glass buttons are leveled with the traffic
            // lights and the banner art is the only background.
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button { if !model.path.isEmpty { model.path.removeLast() } } label: {
                        Image(icon: .back, 15).accessibilityLabel("Back")
                    }
                    .help("Back")
                }
                ToolbarItemGroup {
                    Button(action: copy) {
                        ToolbarIcon(copied ? .done : .copy).accessibilityLabel(copied ? "Copied" : "Copy")
                    }
                    .help("Copy Command")
                    Button { model.favorites.toggle(skillId) } label: {
                        ToolbarIcon(fav ? .starFilled : .starOutline).accessibilityLabel(fav ? "Unfavorite" : "Favorite")
                    }
                    .help(fav ? "Unfavorite" : "Favorite")
                    if let skill = model.skill(skillId), let removal = skill.removal {
                        Button { model.deleteSkill(skill) } label: {
                            Image(icon: .bin, 14).accessibilityLabel(removal.title)
                        }
                        .help(removal.title)
                    }
                }
            }
            .toolbarBackground(.hidden, for: .windowToolbar)  // transparent — the banner is the only background
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(1.3))
                copied = false
            }
    }

    private func copy() {
        guard let skill = model.skill(skillId) else { return }
        model.copySkill(skill)
        copied = true
    }
}

/// A toolbar button's icon. One melts into the next when what the button says changes.
private struct ToolbarIcon: View {
    let icon: Icon
    init(_ icon: Icon) { self.icon = icon }
    var body: some View {
        ZStack { Image(icon: icon, 14).id(icon).transition(.blurReplace) }
            .animation(.flow, value: icon)
    }
}

struct GridRepresentable: NSViewControllerRepresentable {
    let model: SkelfModel
    let folderId: String
    let query: String
    let token: Int
    let favToken: Int
    let onOpenSkill: (String) -> Void
    let onOpenFolder: (String) -> Void
    let onBar: (GridViewController.Bar) -> Void

    func makeNSViewController(context: Context) -> GridViewController {
        let vc = GridViewController(model: model, folderId: folderId)
        vc.onOpenSkill = onOpenSkill
        vc.onOpenFolder = onOpenFolder
        vc.onBar = onBar
        return vc
    }
    func updateNSViewController(_ vc: GridViewController, context: Context) {
        vc.onOpenSkill = onOpenSkill
        vc.onOpenFolder = onOpenFolder
        vc.apply(query: query, token: token, favToken: favToken)
    }
}

struct DetailRepresentable: NSViewRepresentable {
    let model: SkelfModel
    let skillId: String
    let token: Int
    let favToken: Int

    final class Coordinator { var lastSkillId = ""; var lastToken = -1 }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SkillDetailView {
        let v = SkillDetailView(frame: .zero)
        v.onCopy = { model.copySkill($0) }
        return v
    }
    func updateNSView(_ v: SkillDetailView, context: Context) {
        let c = context.coordinator
        // full reconfigure (re-renders the SKILL.md) only when the skill or data changes.
        if let s = model.skill(skillId), c.lastSkillId != skillId || c.lastToken != token {
            v.configure(s, isFavorite: model.favorites.isFavorite(skillId))
            c.lastSkillId = skillId; c.lastToken = token
        }
    }
}

// MARK: - Menu-bar popover (Passwords-style: Favorites + Folders containers)
