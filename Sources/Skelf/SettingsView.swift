// The Settings window, laid out as Stage's: the panes in a sidebar on the left and, on the right,
// the open pane's title over its rows. A row is an icon, a name and a control, as in StarHash.

import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, skills, appearance, updates
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var icon: Icon {
        switch self {
        case .general: return .gear
        case .skills: return .folder
        case .appearance: return .brush
        case .updates: return .update
        }
    }
}

struct SettingsView: View {
    static let size = CGSize(width: 680, height: 456)
    @Bindable var settings: AppSettings
    /// The pane last shown, so Settings opens where it was left.
    @AppStorage("settingsPane") private var pane = SettingsPane.general
    @Namespace private var places

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            ViewThatFits(in: .vertical) {
                page.frame(maxHeight: .infinity, alignment: .top)
                ScrollView { page }.scrollIndicators(.never)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color.page)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                SkelfMark()
                Text("Settings").font(.skelf(19, .bold)).foregroundStyle(Color.ink)
            }
            .padding(.horizontal, 18)
            .padding(.top, 50)                                // clear of the window's buttons
            .padding(.bottom, 16)

            VStack(spacing: 2) {
                ForEach(SettingsPane.allCases) { item in
                    Button { pane = item } label: { SidebarRow(pane: item, selected: pane == item) }
                        .buttonStyle(.plain)
                        .matchedGeometryEffect(id: item, in: places)
                }
            }
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.ink.opacity(0.09))
                    .matchedGeometryEffect(id: pane, in: places, isSource: false)
            }
            .animation(.flow, value: pane)
            .padding(.horizontal, 10)

            Spacer(minLength: 0)
        }
        .frame(width: 200)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .trailing) { Rectangle().fill(Color.outline).frame(width: 1) }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(pane.title).font(.skelf(26, .bold)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            switch pane {
            case .general: GeneralPane(settings: settings)
            case .skills: PlacesList()
            case .appearance: AppearancePane(settings: settings)
            case .updates: UpdatesPane(settings: settings)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.top, 36)
        .padding(.bottom, 24)
    }
}

private struct SidebarRow: View {
    let pane: SettingsPane
    let selected: Bool
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 10) {
            Image(icon: pane.icon, 14).accessibilityHidden(true)
            Text(pane.title).font(.skelf(14, selected ? .semibold : .medium))
            Spacer(minLength: 4)
        }
        .foregroundStyle(selected ? Color.ink : .quiet)
        .padding(.horizontal, 9)
        .frame(height: 32)
        .background(Color.ink.opacity(hovered && !selected ? 0.05 : 0), in: .rect(cornerRadius: 9, style: .continuous))
        .contentShape(.rect)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The mark of the app, as the menu bar shows it.
struct SkelfMark: View {
    private static let image: NSImage? = {
        let image = skelfResourceBundle.url(forResource: "skelf-menubar", withExtension: "pdf").flatMap(NSImage.init(contentsOf:))
        image?.isTemplate = true
        return image
    }()
    var body: some View {
        if let image = Self.image { Image(nsImage: image).resizable().frame(width: 25, height: 18).foregroundStyle(Color.ink).accessibilityHidden(true) }
    }
}

// MARK: - Panes

private struct GeneralPane: View {
    @Bindable var settings: AppSettings
    var body: some View {
        SettingsGroup {
            SwitchRow(.login, "Launch at Login", $settings.launchAtLogin)
            SwitchRow(.menuBar, "Menu Bar Only", $settings.menuBarOnly)
            SwitchRow(.keyboard, "Open with \(GlobalHotKey.displayString)", $settings.globalHotKey)
            SwitchRow(.volume, "Play Sounds", $settings.playSounds)
            SwitchRow(.sparkles, "Apple Intelligence", $settings.useAIFeatures)
        }
    }
}

private struct AppearancePane: View {
    @Bindable var settings: AppSettings
    @State private var refreshing = false
    var body: some View {
        CapsuleChoice(selection: $settings.appearance, options: AppAppearance.allCases.map { ($0, $0.label) })
        SettingsGroup {
            SwitchRow(.picture, "Space Pictures", $settings.usePaintings)
            ButtonRow(.refresh, "Download Pictures Again", button: refreshing ? "Refreshing…" : "Refresh") {
                refreshing = true
                ArtStore.shared.clearCache()
                NotificationCenter.default.post(name: AppSettings.artChanged, object: nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { refreshing = false }
            }
            .disabled(refreshing || !settings.usePaintings)
            SwitchRow(.wind, "Reduce Motion", $settings.reduceMotion)
        }
    }
}

private struct UpdatesPane: View {
    @Bindable var settings: AppSettings
    private var version: String {
        skelfReleaseChannel == .production ? "Skelf \(skelfShortVersion)" : "Skelf \(skelfShortVersion) (\(skelfReleaseChannel.label))"
    }
    var body: some View {
        SettingsGroup {
            ButtonRow(.box, version, button: "Check Now") {
                NSApp.sendAction(#selector(AppDelegate.checkForUpdates), to: nil, from: nil)
            }
            SwitchRow(.clock, "Check Automatically", $settings.autoCheckUpdates)
            SwitchRow(.beta, "Include Beta Releases", $settings.betaChannel)
        }
        if skelfReleaseChannel != .production, !FeatureFlags.all.isEmpty { flags }
    }

    /// Feature flags, listed only in dev and beta builds: production users never see in-flight work.
    /// Each row pins the flag on or off; its words say what it would do on its own.
    private var flags: some View {
        SettingsGroup("Feature Flags") {
            ForEach(FeatureFlags.all) { flag in
                SwitchRow(.bolt, flag.title, Binding(get: { FeatureFlags.isOn(flag.name) },
                                                     set: { FeatureFlags.setOverride($0, for: flag) }))
                    .help(flag.summary + (FeatureFlags.hasOverride(flag) ? " Pinned. Delete flag.\(flag.name) to restore the default." : ""))
            }
        }
    }
}

// MARK: - Parts

/// A card of rows with a hairline between them, as StarHash's settings are.
struct SettingsGroup<Rows: View>: View {
    let title: String?
    let rows: Rows
    init(_ title: String? = nil, @ViewBuilder rows: () -> Rows) { self.title = title; self.rows = rows() }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.skelf(13)).foregroundStyle(Color.quiet).padding(.leading, 16) }
            Group(subviews: rows) { rows in
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { Rectangle().fill(Color.outline).frame(height: 1).padding(.horizontal, 16) }
                        row
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.outline, lineWidth: 1))
            }
        }
    }
}

/// What a row is about: its icon and its name.
struct RowName: View {
    let icon: Icon
    let title: String
    var body: some View {
        HStack(spacing: 12) {
            Image(icon: icon, 15).frame(width: 20).accessibilityHidden(true)
            Text(title).font(.skelf(14)).lineLimit(1)
        }
        .foregroundStyle(Color.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SwitchRow: View {
    let icon: Icon
    let title: String
    @Binding var isOn: Bool
    init(_ icon: Icon, _ title: String, _ isOn: Binding<Bool>) { self.icon = icon; self.title = title; _isOn = isOn }

    var body: some View {
        Toggle(isOn: $isOn) { RowName(icon: icon, title: title) }
            .toggleStyle(InkSwitch())
            .padding(.horizontal, 16)
            .frame(height: 50)
    }
}

struct ButtonRow: View {
    let icon: Icon
    let title: String
    let button: String
    let action: () -> Void
    init(_ icon: Icon, _ title: String, button: String, action: @escaping () -> Void) {
        self.icon = icon; self.title = title; self.button = button; self.action = action
    }
    var body: some View {
        HStack(spacing: 16) {
            RowName(icon: icon, title: title)
            Button(button, action: action).buttonStyle(QuietButtonStyle(width: 104, height: 28))
        }
        .padding(.horizontal, 16)
        .frame(height: 50)
    }
}

/// A switch in the text color. The system's has a white knob, which a white switch would hide.
private struct InkSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label
        }
        .buttonStyle(Track(isOn: configuration.isOn))
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// The switch itself. Held down, the knob spreads toward the other side, and then flows there.
private struct Track: ButtonStyle {
    let isOn: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 16) {
            configuration.label
            Capsule()
                .fill(Color.ink.opacity(isOn ? 1 : 0.16))
                .frame(width: 48, height: 22)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(isOn ? Color.onFill : .white)
                        .frame(width: configuration.isPressed ? 34 : 28)
                        .padding(2)
                }
                .animation(.flow, value: isOn)
                .animation(.flow, value: configuration.isPressed)
        }
        .contentShape(.rect)
    }
}

/// One of a few, side by side and equally wide. What is chosen is one capsule, which flows over.
private struct CapsuleChoice<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]
    @Namespace private var places

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.0) { value, label in
                Button { selection = value } label: {
                    name(label, .medium).foregroundStyle(Color.ink).contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .background(Color.ink.opacity(0.07), in: .capsule)
                .matchedGeometryEffect(id: value, in: places)
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
        // The same names in the other color, seen only through the capsule, so they turn as it passes.
        .overlay {
            HStack(spacing: 6) {
                ForEach(options, id: \.0) { _, label in name(label, .semibold) }
            }
            .foregroundStyle(Color.onFill)
            .background(Color.ink.padding(-8))
            .mask { Capsule().matchedGeometryEffect(id: selection, in: places, isSource: false) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .animation(.flow, value: selection)
    }

    private func name(_ label: String, _ weight: NSFont.Weight) -> some View {
        Text(label).font(.skelf(13, weight)).frame(maxWidth: .infinity).frame(height: 34)
    }
}
