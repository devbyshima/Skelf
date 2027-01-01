// The first thing a new user sees, in the main window and before the grid: what Skelf is, the skills
// it found, and how to use them, each shown by the isometric world behind it (OnboardingScene). The
// title and the button stay where they are from step to step; only the world between them moves.
// Help ▸ Welcome to Skelf shows it again.

import AppKit
import SceneKit
import SwiftUI

enum Onboarding {
    private static let key = "onboarded"

    /// Whether this launch is somebody's first. Asked before the app writes anything of its own:
    /// whoever used Skelf before there was an onboarding has settings from then and isn't stopped.
    static func isDue() -> Bool {
        let saved = UserDefaults.standard
        if saved.object(forKey: key) == nil {
            saved.set(saved.object(forKey: "NSWindow Frame SkelfMainWindow") != nil || saved.object(forKey: "folderTreeV1") != nil, forKey: key)
        }
        return !saved.bool(forKey: key)
    }
    static func finish() { UserDefaults.standard.set(true, forKey: key) }
}

struct OnboardingView: View {
    let model: SkelfModel
    let finish: () -> Void
    @State private var step = OnboardingStep.welcome
    @Bindable private var settings = AppSettings.shared
    private let places = SkillPlaces.shared
    @Environment(\.colorScheme) private var look

    var body: some View {
        NavigationStack {                                    // for its toolbar, the same as the grid's
            GeometryReader { space in
                let page = space.size
                let wide = page.width >= 860
                let free = CGRect(x: 0, y: 48, width: page.width, height: max(page.height - 48 - 176, 60))
                let panel = step == .found || step == .settings
                ZStack {
                    WorldView(skills: model.store.skills, switches: switches.map { ($0.icon, $0.isOn.wrappedValue) }, step: step, box: box(in: free, beside: panel && wide))
                        .id(look)                            // its things have other colors then
                        .opacity(panel && !wide ? 0 : 1)
                        .accessibilityHidden(true)
                    if panel {
                        controls
                            .frame(width: min(400, page.width - 48))
                            .frame(maxHeight: free.height)
                            .position(x: wide ? page.width / 2 + min(400, page.width / 2 - 40) / 2 + 24 : page.width / 2, y: free.midY)
                            .transition(.blurReplace)
                    }
                    VStack(spacing: 24) {
                        Spacer()
                        Text(title)
                            .font(.skelf(page.width < 860 ? 26 : 34, .bold))
                            .foregroundStyle(Color.ink)
                            .multilineTextAlignment(.center)
                            .contentTransition(.numericText())
                            .id(step)
                            .transition(.blurReplace)
                            .accessibilityAddTraits(.isHeader)
                        Button(step == .settings ? "Open Skelf" : "Continue", action: next)
                            .buttonStyle(MainButtonStyle(width: 200, height: 42))
                            .keyboardShortcut(.defaultAction)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 44)
                }
                .frame(width: page.width, height: page.height)
            }
            .ignoresSafeArea()
            .background(Color.page)
            .navigationTitle("Skelf")
            .toolbar(removing: .title)
            .toolbar {
                ToolbarItem(placement: .navigation) { BackDrop(shown: step != .welcome, action: back) }
                    .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .principal) { SkelfName() }
                    .sharedBackgroundVisibility(.hidden)
            }
        }
    }

    private var title: String {
        switch step {
        case .welcome: "All Your Claude Skills in One Place"
        case .found:
            switch places.count {
            case 0: "No Skills Found Yet"
            case 1: "1 Skill Found"
            default: "\(places.count) Skills Found"
            }
        case .copy: "Copy One, Paste It into Claude"
        case .menu: "\(GlobalHotKey.displayString) Opens It Anywhere"
        case .settings: "Make It Yours"
        }
    }

    private func box(in free: CGRect, beside panel: Bool) -> CGRect {
        let inset = min(free.width * 0.06, 60)
        return panel ? CGRect(x: inset, y: free.minY + 10, width: free.width / 2 - inset - 10, height: free.height - 20)
            : free.insetBy(dx: inset, dy: 0)
    }

    @ViewBuilder private var controls: some View {
        ViewThatFits(in: .vertical) {
            rows
            ScrollView { rows }.scrollIndicators(.never)
        }
    }
    @ViewBuilder private var rows: some View {
        if step == .found {
            PlacesList()
        } else {
            SettingsGroup { ForEach(switches) { SwitchRow($0.icon, $0.title, $0.isOn) } }
        }
    }

    private struct Setting: Identifiable {
        let icon: Icon
        let title: String
        let isOn: Binding<Bool>
        var id: String { title }
    }
    private var switches: [Setting] {
        [Setting(icon: .keyboard, title: "Open with \(GlobalHotKey.displayString)", isOn: $settings.globalHotKey),
         Setting(icon: .login, title: "Launch at Login", isOn: $settings.launchAtLogin),
         SkillFinder.shared.isAvailable
            ? Setting(icon: .sparkles, title: "Apple Intelligence", isOn: $settings.useAIFeatures)
            : Setting(icon: .volume, title: "Play Sounds", isOn: $settings.playSounds)]
    }

    private func next() {
        guard let next = OnboardingStep(rawValue: step.rawValue + 1) else { return finish() }
        withAnimation(.flow) { step = next }
    }
    private func back() {
        guard let last = OnboardingStep(rawValue: step.rawValue - 1) else { return }
        withAnimation(.flow) { step = last }
    }
}

// MARK: - The world in the window

private struct WorldView: NSViewRepresentable {
    let skills: [Skill]
    let switches: [(Icon, Bool)]
    let step: OnboardingStep
    let box: CGRect
    @Environment(\.colorScheme) private var look

    func makeNSView(context: Context) -> WorldSceneView {
        WorldSceneView(skills: Self.shown(skills), switches: switches, dark: look == .dark)
    }
    func updateNSView(_ view: WorldSceneView, context: Context) {
        view.show(step, in: box)
        for (i, item) in switches.enumerated() { view.turn(i, on: item.1) }
    }

    /// The skills whose cards are shown: short names first, which can be read at this size.
    private static func shown(_ skills: [Skill]) -> [Skill] {
        let short = skills.filter { $0.enabled && $0.initiator.count <= 13 }
        let order = short + skills.filter { !($0.enabled && $0.initiator.count <= 13) }
        return Array(order.prefix(OnboardingWorld.count(of: skills.count)))
    }
}

/// Draws the world, and only for as long as something in it moves.
final class WorldSceneView: SCNView {
    private let world: OnboardingWorld
    private var link: CADisplayLink?
    private var last = 0.0
    private var step: OnboardingStep?
    private var states: [Bool]
    private var monitor: Any?

    init(skills: [Skill], switches: [(Icon, Bool)], dark: Bool) {
        states = switches.map(\.1)
        world = OnboardingWorld(faces: Self.faces(skills), switches: switches, dark: dark)
        super.init(frame: .zero, options: nil)
        scene = world.scene
        pointOfView = world.camera
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        for (i, skill) in skills.enumerated() where ArtStore.shared.picture(skill.id) == nil {
            ArtStore.shared.fetch(skill) { [weak self] picture in
                guard let self, let picture else { return }
                self.world.show(picture, on: i)
            }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    /// A skill's own picture, or until that has been downloaded one that's in the app. With no
    /// skills at all there are a few made up ones.
    private static func faces(_ skills: [Skill]) -> [OnboardingWorld.Face] {
        let names = CardFace.names, bundled = names.compactMap(CardFace.bundled)
        if skills.isEmpty { return zip(names, bundled).map { .init(name: $0, command: "/" + $0, picture: $1) } }
        return skills.enumerated().map { i, skill in
            var picture = ArtStore.shared.picture(skill.id)
            if picture == nil, AppSettings.shared.usePaintings, !bundled.isEmpty { picture = bundled[i % bundled.count] }
            return .init(name: skill.name, command: skill.initiator, picture: picture ?? SkillArtView.themedImage(skill))
        }
    }

    func show(_ next: OnboardingStep, in box: CGRect) {
        world.fill(box, of: bounds.size == .zero ? CGSize(width: box.maxX, height: box.maxY) : bounds.size)
        if next != step {
            step = next
            world.go(to: next)
            if Animation.flow == nil { world.settle() }
        }
        boxes = box
        wake()
    }
    private var boxes = CGRect.zero

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        world.fill(boxes, of: size)
        wake()
    }

    func turn(_ index: Int, on: Bool) {
        guard states.indices.contains(index), states[index] != on else { return }
        states[index] = on
        world.turn(index, on: on)
        wake()
    }

    // MARK: Time

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard window != nil else { return }
        let link = displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
        // The three keys go down with the keyboard's own.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .keyUp]) { [weak self] event in
            self?.press(event)
            return event
        }
    }

    private func wake() {
        guard let link, link.isPaused else { return }
        last = 0
        link.isPaused = false
    }

    @objc private func tick(_ link: CADisplayLink) {
        let time = last == 0 ? 1 / 60 : link.targetTimestamp - last
        last = link.targetTimestamp
        if !world.advance(time) { link.isPaused = true }
    }

    private func press(_ event: NSEvent) {
        switch event.type {
        case .flagsChanged:
            world.press(0, down: event.modifierFlags.contains(.option))
            world.press(1, down: event.modifierFlags.contains(.command))
        default:
            guard event.charactersIgnoringModifiers?.lowercased() == "s" else { return }
            world.press(2, down: event.type == .keyDown)
        }
        wake()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // nothing in it is for the mouse
}
