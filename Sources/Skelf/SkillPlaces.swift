// Where the skills were found, and what to do when one is missing: Skelf looks in Claude's own
// folders and in the usual code folders by itself. For a project kept elsewhere it can go through
// the whole home folder, or take a folder the user picks. Shown in the onboarding and in Settings.

import AppKit
import SwiftUI

extension SkillStore {
    private static let addedKey = "skillFolders"

    /// Folders with skills outside the places Skelf knows: picked by the user, or found by a search.
    static var addedFolders: [String] {
        get { UserDefaults.standard.stringArray(forKey: addedKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: addedKey) }
    }

    /// Goes through the home folder for projects with skills in them that aren't in `known` (the
    /// names of the skills already here). Left out is what holds no projects: the Library, media,
    /// apps, and everything that's hidden or built. The first time, macOS asks whether Skelf may
    /// look into Documents, Desktop and Downloads.
    static func projects(in home: URL, without known: Set<String>) -> [String] {
        let files = FileManager.default
        let skipped: Set<String> = ["Library", "Applications", "Pictures", "Music", "Movies", "Public"]
        var found: [String] = [], folders = [(home, 0)], visited = 0
        while let (folder, depth) = folders.popLast(), visited < 80_000 {
            visited += 1
            let names = [".claude/skills", ".agents/skills"].flatMap { skillNames(in: folder.appendingPathComponent($0)) }
            // The home folder's own are Claude's, and known.
            if depth > 0, !known.isSuperset(of: names) { found.append(folder.path) }
            guard depth < 9 else { continue }
            let children = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey],
                                                           options: [.skipsHiddenFiles])) ?? []
            for child in children {
                let kind = try? child.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])
                guard kind?.isDirectory == true, kind?.isPackage != true, kind?.isSymbolicLink != true else { continue }
                let name = child.lastPathComponent
                if buildFolders.contains(name) || (depth == 0 && skipped.contains(name)) { continue }
                folders.append((child, depth + 1))
            }
        }
        return found
    }

    /// The skills that stand in a folder, each in a folder of its own.
    static func skillNames(in folder: URL) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0 + "/SKILL.md").path) }
    }
}

/// The places and their counts, for whoever shows them.
@Observable
final class SkillPlaces {
    static let shared = SkillPlaces()

    struct Place: Identifiable {
        let id: String
        let icon: Icon
        let name: String
        let count: Int
        var isEmpty: Bool { count == 0 }   // swiftlint:disable:this empty_count
        /// Only a folder that was added can be taken away again.
        var folder: String?
    }
    enum Search: Equatable { case none, running, done(Int) }

    private(set) var places: [Place] = []
    private(set) var count = 0
    private(set) var search = Search.none
    /// Reads the skills again, after the folders have changed.
    @ObservationIgnored var reload: () -> Void = {}
    @ObservationIgnored private var known: Set<String> = []

    func update(_ skills: [Skill]) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        // A folder can be a link to where it really is, so both spellings of a path count.
        func spellings(_ path: String) -> Set<String> { [path, URL(fileURLWithPath: path).resolvingSymlinksInPath().path] }
        let personal = (SkillStore.configBases() + [home.appendingPathComponent(".agents")]).map { spellings($0.path) }
        let added = SkillStore.addedFolders.map { (path: $0, spellings: spellings($0)) }
        func holds(_ folder: Set<String>, _ skill: Set<String>) -> Bool { folder.contains { top in skill.contains { ($0 + "/").hasPrefix(top + "/") } } }
        var counts: [String: Int] = [:]
        for skill in skills {
            let at = spellings((skill.dirPath as NSString).deletingLastPathComponent)
            let place: String
            if skill.plugin != nil {
                place = "plugins"
            } else if skill.preinstalled || !skill.isOnDisk {
                place = "claude"
            } else if let folder = added.first(where: { holds($0.spellings, at) }) {
                place = folder.path
            } else {
                place = personal.contains { holds($0, at) } ? "personal" : "projects"
            }
            counts[place, default: 0] += 1
        }
        places = [("personal", Icon.user, "Personal"), ("projects", .branch, "Projects"), ("plugins", .puzzle, "Plugins"), ("claude", .sparkles, "From Claude")]
            .map { Place(id: $0.0, icon: $0.1, name: $0.2, count: counts[$0.0] ?? 0) }
        places += added.map { Place(id: $0.path, icon: .folder, name: ($0.path as NSString).lastPathComponent, count: counts[$0.path] ?? 0, folder: $0.path) }
        count = skills.count
        known = Set(skills.map(\.id))
    }

    func searchHome() {
        guard search != .running else { return }
        search = .running
        let known = known, before = count
        Task { @MainActor in
            let found = await Task.detached(priority: .userInitiated) {
                SkillStore.projects(in: FileManager.default.homeDirectoryForCurrentUser, without: known)
            }.value
            add(found)
            search = .done(count - before)
        }
    }

    func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.showsHiddenFiles = true
        panel.prompt = "Add"
        panel.message = "Pick a folder with skills in it, or a project."
        guard panel.runModal() == .OK, var folder = panel.url else { return }
        // A single skill was picked: what holds it is the folder.
        if FileManager.default.fileExists(atPath: folder.appendingPathComponent("SKILL.md").path) { folder.deleteLastPathComponent() }
        guard !SkillStore.roots(inAdded: folder).isEmpty else {
            let alert = NSAlert()
            alert.messageText = "No Skills in “\(folder.lastPathComponent)”"
            alert.informativeText = "A skill is a folder with a SKILL.md in it.".withoutOrphans
            alert.runModal()
            return
        }
        add([folder.path])
    }

    func remove(_ folder: String) {
        SkillStore.addedFolders.removeAll { $0 == folder }
        search = .none
        reload()
    }

    private func add(_ folders: [String]) {
        let new = folders.filter { !SkillStore.addedFolders.contains($0) }
        guard !new.isEmpty else { return }
        SkillStore.addedFolders += new
        reload()
    }
}

/// A row for each place with the number of skills in it, and the two ways to find more.
struct PlacesList: View {
    private let model = SkillPlaces.shared

    var body: some View {
        VStack(spacing: 18) {
            found
            SettingsGroup("Missing One?") {
                ButtonRow(.search, searchTitle, button: model.search == .running ? "Searching…" : "Search") { model.searchHome() }
                    .disabled(model.search == .running)
                ButtonRow(.added, "Another Folder", button: "Add") { model.pickFolder() }
            }
        }
        .animation(.flow, value: model.count)
    }

    private var found: some View {
        SettingsGroup {
            ForEach(model.places) { place in
                HStack(spacing: 16) {
                    RowName(icon: place.icon, title: place.name)
                    if let folder = place.folder {
                        Button { withAnimation(.flow) { model.remove(folder) } } label: { Image(icon: .cross, 12).frame(width: 28, height: 28).contentShape(.circle) }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.quiet)
                            .help("Remove \(place.name) from Skelf")
                            .accessibilityLabel("Remove \(place.name)")
                    }
                    Text("\(place.count)")
                        .font(.skelf(14, .semibold)).monospacedDigit()
                        .foregroundStyle(place.isEmpty ? Color.quiet : .ink)
                        .contentTransition(.numericText())
                }
                .padding(.horizontal, 16)
                .frame(height: 46)
                .help(place.folder ?? "")
                .accessibilityElement(children: .contain)
            }
        }
    }

    private var searchTitle: String {
        switch model.search {
        case .none, .running: "Home Folder"
        case .done(0): "Nothing Was Missing"
        case .done(let more): "Found \(more) More"
        }
    }
}
