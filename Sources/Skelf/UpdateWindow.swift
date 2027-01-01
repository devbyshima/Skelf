// The update window: the app's icon and the new version, a row for each thing the release did, and
// Skip / Later / Install. Once installing, the buttons turn into the progress (download, verify,
// install, relaunch).

import SwiftUI
import AppKit

@Observable final class UpdateModel {
    enum Phase: Equatable {
        case available
        case downloading(Double)        // 0…1
        case verifying
        case installing
        case relaunching
        case failed(String)

        /// True while a download/install is underway (the window's chrome locks down then).
        var isInstalling: Bool {
            switch self {
            case .available, .failed: return false
            default: return true
            }
        }
    }

    var phase: Phase = .available
    let newVersion: String
    let changes: [ReleaseChange]

    var onInstall: () -> Void = {}
    var onSkip: () -> Void = {}
    var onLater: () -> Void = {}
    var onOpenPage: () -> Void = {}

    init(newVersion: String, notes: String) {
        self.newVersion = newVersion
        changes = ReleaseChange.all(in: notes)
    }
}

// MARK: - What the release did

/// One change out of the release's notes, short enough for one row. The whole of it is on GitHub.
struct ReleaseChange: Identifiable {
    let id: Int
    let section: String
    let text: String

    var icon: Icon {
        switch section.lowercased() {
        case "added": return .added
        case "removed", "deprecated": return .removed
        case "fixed": return .done
        case "security": return .shield
        default: return .refresh
        }
    }

    /// Every item of the notes (CHANGELOG.md's own form), under the heading it stands below.
    static func all(in notes: String) -> [ReleaseChange] {
        var changes: [ReleaseChange] = []
        var section = "Changed", item: [String] = []
        func close() {
            let line = headline(item.joined(separator: " "))
            if !line.isEmpty { changes.append(ReleaseChange(id: changes.count, section: section, text: line)) }
            item = []
        }
        for raw in notes.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") {
                close()
                section = line.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
            } else if raw.hasPrefix("- ") || raw.hasPrefix("* ") {
                close()
                item = [String(raw.dropFirst(2))]
            } else if line.isEmpty || line.hasPrefix("- ") || line.hasPrefix("* ") {
                close()                                     // what follows only explains the item
            } else if !item.isEmpty {
                item.append(line)
            }
        }
        close()
        return changes
    }

    /// What an item opens with in bold, or else its first sentence up to a dash or a colon, without
    /// the markup.
    private static func headline(_ item: String) -> String {
        var lead = item
        if item.hasPrefix("**"), let end = item.dropFirst(2).range(of: "**") {
            lead = String(item.dropFirst(2)[..<end.lowerBound])
        }
        let plain = (try? AttributedString(markdown: lead)).map { String($0.characters) } ?? lead
        var first = plain
        plain.enumerateSubstrings(in: plain.startIndex..., options: .bySentences) { sentence, _, _, stop in
            first = sentence ?? plain
            stop = true
        }
        for mark in [" \u{2014} ", ": "] { first = first.components(separatedBy: mark)[0] }
        return first.withoutDashes.trimmingCharacters(in: CharacterSet(charactersIn: ".: "))
    }
}

// MARK: - The window's SwiftUI content

/// The icon and the version, a row for each change, three buttons. As tall as its rows, and past a
/// handful of them the rows scroll.
struct UpdateView: View {
    @Bindable var model: UpdateModel

    private static let width: CGFloat = 400, side: CGFloat = 18, gap: CGFloat = 8
    private static let button = (width - 2 * side - 2 * gap) / 3
    private static let wideButton = (width - 2 * side - gap) / 2

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if case .failed(let message) = model.phase {
                Text(message.withoutOrphans)
                    .font(.skelf(13))
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !model.changes.isEmpty {
                changes
            }
            footer
        }
        .padding(EdgeInsets(top: 36, leading: Self.side, bottom: Self.side, trailing: Self.side))
        .frame(width: Self.width)
        .background(Color.page)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                .resizable()
                .frame(width: 52, height: 52)
                .padding(-4)                                // the icon's own margin
                .accessibilityHidden(true)
            Text("Skelf \(model.newVersion)")
                .font(.skelf(20, .bold))
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button { model.onOpenPage() } label: {
                HStack(spacing: 6) {
                    Text("Release Notes")
                    Image(icon: .external)
                }
            }
            .buttonStyle(.plain)
            .font(.skelf(13))
            .foregroundStyle(Color.quiet)
            .frame(height: 30)
            .contentShape(.rect)
        }
    }

    @ViewBuilder private var changes: some View {
        let shown: CGFloat = 4.5                            // the half row says there is more below
        Group {
            if CGFloat(model.changes.count) > shown {
                ScrollView { rows }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: shown * (ChangeRow.height + 1))
            } else {
                rows
            }
        }
        .clipShape(.rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.outline, lineWidth: 1))
        .opacity(model.phase.isInstalling ? 0.5 : 1)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(model.changes) { change in
                if change.id > 0 { Color.outline.frame(height: 1).padding(.horizontal, 14) }
                ChangeRow(change: change)
            }
        }
    }

    // Buttons when available; progress while installing; the ways out after a failure.
    private var footer: some View {
        ZStack(alignment: .trailing) {
            if case .failed = model.phase {
                HStack(spacing: Self.gap) {
                    Button("Close") { model.onLater() }
                        .buttonStyle(QuietButtonStyle(width: Self.wideButton))
                        .keyboardShortcut(.cancelAction)
                    Button("Download Page") { model.onOpenPage(); model.onLater() }
                        .buttonStyle(MainButtonStyle(width: Self.wideButton))
                        .keyboardShortcut(.defaultAction)
                }
            } else {
                let busy = model.phase.isInstalling
                if !busy {
                    HStack(spacing: Self.gap) {
                        Button("Skip") { model.onSkip() }
                            .buttonStyle(QuietButtonStyle(width: Self.button))
                            .help("Skip this version")
                        Button("Later") { model.onLater() }
                            .buttonStyle(QuietButtonStyle(width: Self.button))
                            .keyboardShortcut(.cancelAction)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // Install, which stretches over the whole row and then fills up.
                ZStack(alignment: .trailing) {
                    if busy {
                        progress.frame(width: Self.width - 2 * Self.side)
                    } else {
                        Button("Install") { model.onInstall() }
                            .buttonStyle(MainButtonStyle(width: Self.button))
                            .keyboardShortcut(.defaultAction)
                    }
                }
                .frame(width: busy ? Self.width - 2 * Self.side : Self.button, alignment: .trailing)
                .background(Color.page)
                .clipShape(.capsule)
            }
        }
        .frame(height: 30)
        .animation(model.phase.isInstalling ? .flow : nil, value: model.phase.isInstalling)
    }

    private var progress: some View {
        switch model.phase {
        case .downloading(let part): ProgressPill(label: "Downloading", part: part)
        case .verifying: ProgressPill(label: "Verifying")
        case .relaunching: ProgressPill(label: "Relaunching")
        default: ProgressPill(label: "Installing")
        }
    }
}

private struct ChangeRow: View {
    static let height: CGFloat = 38
    let change: ReleaseChange

    var body: some View {
        HStack(spacing: 10) {
            Image(icon: change.icon, 14)
                .accessibilityLabel(change.section)
            Text(change.text)
                .font(.skelf(13))
                .lineLimit(1)
                .truncationMode(.tail)
                .help(change.text)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 14)
        .frame(height: Self.height)
        .accessibilityElement(children: .combine)
    }
}

/// The row of buttons turned into the install's progress: it fills as the download comes in.
private struct ProgressPill: View {
    let label: String
    var part: Double?

    var body: some View {
        ZStack {
            if let part {
                title(Color.ink)
                GeometryReader { room in
                    ZStack {
                        Color.ink
                        title(Color.onFill)
                    }
                    .mask(alignment: .leading) { Rectangle().frame(width: room.size.width * min(max(part, 0), 1)) }
                }
                .accessibilityHidden(true)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    title(Color.ink)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.ink.opacity(0.09))
        .clipShape(.capsule)
    }

    private func title(_ color: Color) -> some View {
        Text(part.map { "\(label) \(Int(($0 * 100).rounded()))%" } ?? label)
            .font(.skelf(13))
            .monospacedDigit()
            .foregroundStyle(color)
            .frame(maxWidth: part == nil ? nil : .infinity)
    }
}

// MARK: - Window controller

/// Owns the single update window and routes the updater's progress into it.
final class UpdateWindowController: NSObject, NSWindowDelegate {
    static let shared = UpdateWindowController()
    private var window: NSWindow?
    private var model: UpdateModel?

    /// Show the prompt for `newVersion`. `onInstall` kicks off the download; the controller flips
    /// the window into its downloading state and locks the close button until it's done (or fails).
    func present(newVersion: String, notes: String,
                 onInstall: @escaping () -> Void, onSkip: @escaping () -> Void,
                 onOpenPage: @escaping () -> Void) {
        if window != nil { dismiss() }

        let m = UpdateModel(newVersion: newVersion, notes: notes)
        m.onInstall = { [weak self] in
            self?.model?.phase = .downloading(0)
            self?.window?.standardWindowButton(.closeButton)?.isEnabled = false
            onInstall()
        }
        m.onSkip = { [weak self] in onSkip(); self?.dismiss() }
        m.onLater = { [weak self] in self?.dismiss() }
        m.onOpenPage = onOpenPage
        model = m

        let host = NSHostingController(rootView: UpdateView(model: m))
        host.sizingOptions = .preferredContentSize             // the window is as tall as what it says
        host.safeAreaRegions = []
        let w = NSWindow(contentViewController: host)
        w.styleMask = [.titled, .closable, .fullSizeContentView]
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        for button in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] { w.standardWindowButton(button)?.isHidden = true }
        w.isMovableByWindowBackground = true
        w.backgroundColor = Theme.page
        w.title = "Software Update"
        w.isReleasedWhenClosed = false
        w.delegate = self
        window = w
        w.centerInScreen()
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Drive the in-window progress from the updater (always called on the main thread).
    func phase(_ p: UpdateModel.Phase) {
        model?.phase = p
        if case .failed = p { window?.standardWindowButton(.closeButton)?.isEnabled = true }
    }

    func dismiss() {
        window?.delegate = nil
        window?.close()
        window = nil
        model = nil
    }

    // Clicking the red close button (allowed only when not mid-install) dismisses the prompt.
    func windowWillClose(_ notification: Notification) {
        window = nil
        model = nil
    }
}
