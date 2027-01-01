// Skill model, on-disk SkillStore, FSEvents watcher, Favorites, and the folder tree.

import AppKit
import SwiftUI
import Observation
import QuartzCore
import CoreServices
import ServiceManagement
import Carbon.HIToolbox

struct Skill: Hashable {
    let id: String
    let name: String
    let description: String
    let version: String?
    let source: String
    let category: String
    let skillPath: String
    let enabled: Bool
    let fileCount: Int
    let installedAt: String?
    let dirPath: String
    /// Who made it, when that's known (nil for a local skill).
    var creator: Creator?
    /// Its page on GitHub has to be found before its creator gets a folder.
    var needsCheck = false
    /// The plugin that brought it, for a plugin's skill.
    var plugin: String?
    /// It came with Claude; nobody had to install it.
    var preinstalled = false
    /// The commit its GitHub page is read at.
    var ref = "HEAD"
    /// How it can be deleted; nil when it can't be.
    var removal: SkillRemoval?
    /// Where the same skill also is, when that isn't shown as a skill of its own.
    var otherCopies: [String] = []

    /// What Claude Code answers to: `/<skill>`, or `/<plugin>:<skill>` for a plugin's skill.
    var initiator: String { "/" + id }
    var skillMDPath: String { dirPath + "/SKILL.md" }
    /// Whose auto-folder it belongs in: the creator's, or the plugin's when nobody is named. What
    /// came with Claude has a folder of its own, apart from the Anthropic skills the user added.
    var folderCreator: Creator? {
        preinstalled ? Creator(name: "Claude", login: "anthropics") : creator ?? plugin.map { Creator(author: $0) }
    }
    /// A skill built into Claude Code has no files to show.
    var isOnDisk: Bool { !dirPath.isEmpty }

    /// Whether this is another copy of `other`: same name, and the same creator or description.
    func isCopy(of other: Skill) -> Bool {
        guard bareCommand == other.bareCommand else { return false }
        if let creator, creator.key == other.creator?.key { return true }
        return !description.isEmpty && description == other.description
    }
    /// The command without its plugin's name.
    var bareCommand: Substring { id.split(separator: ":").last ?? "" }

    /// Whether a search for `q` (lowercased) finds it.
    func matches(_ q: String) -> Bool {
        [name, description, category, source, creator?.name ?? "", plugin ?? ""].contains { $0.lowercased().contains(q) }
    }

    /// The skill's own page in its repo (its folder), not just the repo root. Uses the
    /// `HEAD` ref so it resolves on any default branch (main, master, …), or the exact commit a
    /// plugin was installed from.
    var skillGithubURL: URL? {
        guard source.contains("/") else { return nil }
        var path = skillPath
        for suffix in ["/SKILL.md", "SKILL.md"] where path.hasSuffix(suffix) {
            path = String(path.dropLast(suffix.count)); break
        }
        path = path.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        return encoded.isEmpty
            ? URL(string: "https://github.com/\(source)")
            : URL(string: "https://github.com/\(source)/tree/\(ref)/\(encoded)")
    }
    /// The creator's GitHub profile.
    var creatorGithubURL: URL? {
        creator?.login.flatMap { URL(string: "https://github.com/\($0)") }
    }
}

// MARK: - Store (reads skills live from disk)

final class SkillStore {
    private(set) var skills: [Skill] = []

    // A place skills can live. `installed` holds <id>/SKILL.md. If `enabled` is non-nil a
    // skill is "on" only when <id> also exists there (the .agents↔.claude symlink installer);
    // if nil, every skill found is on (a standard or plugin-provided skills directory).
    struct Root {
        let installed: URL
        let enabled: URL?
        var lock: URL?
        var project: URL?    // the folder whose own .claude settings apply here too
    }

    // Skills live in many places: the `npx skills` installer layout, the standard Claude config
    // dir (relocatable via CLAUDE_CONFIG_DIR / XDG_CONFIG_HOME), and project `.claude/skills`
    // folders inside your code directories. (Plugins' skills come from PluginScanner.) Discover them all so the
    // app works for any user without configuration. Order = metadata priority (the first root to
    // hold a given skill id wins), so the rich installer layout is preferred over bare copies.
    private static var rootCache: [Root] = []
    /// Repos found on the way that publish skills (a `skills/` folder in a git checkout). Nothing
    /// in them is installed; they only tell where a copied skill came from.
    private static var clones: [URL] = []
    private static var rootCacheStamp = Date.distantPast

    /// Discovered roots, cached briefly so the launch reload + watcher setup (and rapid
    /// FSEvents-triggered reloads) don't each re-crawl the disk. `reload()` always re-reads each
    /// root's contents regardless, so new skills in existing roots appear immediately; only a
    /// brand-new root waits out the cache. Manual Refresh Skills calls `invalidateRootCache()`.
    static func discoverRoots() -> [Root] {
        if !rootCache.isEmpty, Date().timeIntervalSince(rootCacheStamp) < 20 { return rootCache }
        let roots = scanRoots()
        rootCache = roots
        rootCacheStamp = Date()
        return roots
    }

    /// Drop the cached root list so the next discovery re-scans the disk.
    static func invalidateRootCache() { rootCache = []; rootCacheStamp = .distantPast }

    private static func scanRoots() -> [Root] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var roots: [Root] = []

        // 1. Explicit override + the `npx skills` installer layout (.agents/skills, with
        //    .claude/skills symlinks marking what's enabled, plus skills-lock.json).
        if let ov = ProcessInfo.processInfo.environment["SKILLS_DEV_DIR"], !ov.isEmpty {
            roots.append(contentsOf: skillRoots(in: URL(fileURLWithPath: (ov as NSString).expandingTildeInPath)))
        }
        roots.append(contentsOf: skillRoots(in: home.appendingPathComponent("Dev")))
        // What was installed for every project is recorded in one global file instead.
        let globalLock = existingFile(home.appendingPathComponent(".agents/.skill-lock.json"))
        var homeRoot = installerRoot(home)   // home's .claude/skills is a config base's, below
        homeRoot.lock = homeRoot.lock.flatMap(existingFile) ?? globalLock
        roots.append(homeRoot)

        // 2. The project Skelf was launched in, if any (installer layout or a plain .claude/skills).
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
        roots.append(contentsOf: skillRoots(in: cwd))

        // 3. Every Claude config base (honoring CLAUDE_CONFIG_DIR / XDG_CONFIG_HOME): its standard
        //    skills/ directory.
        for base in configBases() {
            roots.append(Root(installed: base.appendingPathComponent("skills"), enabled: nil,
                              lock: existingFile(base.appendingPathComponent("skills-lock.json")) ?? globalLock))
        }

        // 4. Recursively scan common code folders for project-level skills in any repo.
        roots.append(contentsOf: projectRoots())

        // 5. The folders that were added by hand, or by a search of the home folder.
        for folder in addedFolders { roots.append(contentsOf: self.roots(inAdded: URL(fileURLWithPath: folder))) }

        // Keep the order, drop duplicate scan targets, and keep only roots that exist.
        var seen = Set<String>()
        return roots.filter { root in
            let path = root.installed.standardizedFileURL.path
            guard seen.insert(path).inserted else { return false }
            return isDirectory(root.installed)
        }
    }

    /// What an added folder holds: skills of its own, a project's, or both.
    static func roots(inAdded folder: URL) -> [Root] {
        let plain = [folder, folder.appendingPathComponent("skills")].map { Root(installed: $0, enabled: nil) }
        return (skillRoots(in: folder) + plain).filter { !skillNames(in: $0.installed).isEmpty }
    }

    /// Both places a folder keeps skills: the installer's `.agents/skills`, then `.claude/skills`
    /// itself, for the ones put there by hand.
    private static func skillRoots(in dir: URL) -> [Root] {
        [installerRoot(dir, project: dir),
         Root(installed: dir.appendingPathComponent(".claude/skills"), enabled: nil,
              lock: existingFile(dir.appendingPathComponent("skills-lock.json")), project: dir)]
    }

    /// The `npx skills` installer layout rooted at `baseDir`.
    private static func installerRoot(_ baseDir: URL, project: URL? = nil) -> Root {
        Root(installed: baseDir.appendingPathComponent(".agents/skills"),
             enabled: baseDir.appendingPathComponent(".claude/skills"),
             lock: baseDir.appendingPathComponent("skills-lock.json"),
             project: project)
    }

    /// Claude's config base directories, most authoritative first. `CLAUDE_CONFIG_DIR` is the
    /// official relocation lever; `XDG_CONFIG_HOME/claude` and the two defaults cover the rest.
    static func configBases() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let env = ProcessInfo.processInfo.environment
        var bases: [URL] = []
        func add(_ url: URL) {
            let p = url.standardizedFileURL.path
            if !bases.contains(where: { $0.standardizedFileURL.path == p }) { bases.append(url) }
        }
        if let c = env["CLAUDE_CONFIG_DIR"], !c.isEmpty {
            add(URL(fileURLWithPath: (c as NSString).expandingTildeInPath))
        }
        add(home.appendingPathComponent(".claude"))
        if let x = env["XDG_CONFIG_HOME"], !x.isEmpty {
            add(URL(fileURLWithPath: (x as NSString).expandingTildeInPath).appendingPathComponent("claude"))
        }
        add(home.appendingPathComponent(".config/claude"))
        return bases
    }

    /// What's built or downloaded into a project, where no project is.
    static let buildFolders: Set<String> = ["node_modules", ".git", ".build", "build", "DerivedData",
        "Pods", ".next", "dist", "out", "target", "vendor", ".venv", "venv", ".cache",
        ".gradle", ".idea", ".svn", "__pycache__", "Carthage", ".swiftpm"]

    /// Bounded crawl of common code directories for project skill folders (the `.agents/skills`
    /// installer layout, a plain `.claude/skills`, or both). Skips heavy build/dependency dirs and caps
    /// the work so it stays cheap to run on launch and on every reload.
    private static func projectRoots() -> [Root] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let starts = ["Dev", "Developer", "Projects", "projects", "code", "Code", "src",
                      "work", "repos", "git", "GitHub", "Documents/GitHub"]
            .map { home.appendingPathComponent($0) }
            .filter { isDirectory($0) }
        var roots: [Root] = []
        clones = []
        var seen = Set<String>()
        var stack: [(URL, Int)] = starts.map { ($0, 0) }
        let maxVisited = 3000, maxDepth = 4
        while let (dir, depth) = stack.popLast(), seen.count < maxVisited {
            guard seen.insert(dir.resolvingSymlinksInPath().path).inserted else { continue }   // skip symlink cycles
            roots.append(contentsOf: skillRoots(in: dir).filter { isDirectory($0.installed) })
            if isDirectory(dir.appendingPathComponent("skills")), existingFile(dir.appendingPathComponent(".git")) != nil {
                clones.append(dir)
            }
            guard depth < maxDepth else { continue }
            let children = (try? fm.contentsOfDirectory(at: dir,
                includingPropertiesForKeys: [.isDirectoryKey], options: [])) ?? []
            for child in children where isDirectory(child) {
                let name = child.lastPathComponent
                // .claude/.agents are detected from their parent above; never descend into
                // hidden dirs (keeps the crawl off skill internals, .git, caches, etc.).
                if name.hasPrefix(".") || buildFolders.contains(name) { continue }
                stack.append((child, depth + 1))
            }
        }
        return roots
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    private static func existingFile(_ url: URL) -> URL? {
        FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // Directories the FSEvents watcher should follow for live add/remove/enable changes.
    static func watchPaths() -> [String] {
        let bases = configBases()
        let roots = discoverRoots()
        // Added up one at a time: as a single sum, older Swift compilers give up on it.
        var paths: [URL] = roots.flatMap { [$0.installed, $0.enabled].compactMap { $0 } }
        paths += Set(roots.compactMap(\.project)).flatMap(ClaudeSettings.files(ofProject:))
        paths += bases.flatMap { PluginScanner.recordFiles(under: $0) }
        paths += ClaudeSkillScanner.recordFiles(configBases: bases)
        paths += bases.flatMap { PluginScanner.installed(under: $0) }.flatMap(\.skillDirs)
        return paths.map(\.path)
    }

    func reload() {
        let fm = FileManager.default
        let dateFmt = DateFormatter(); dateFmt.dateStyle = .medium; dateFmt.timeStyle = .none
        var byId: [String: Skill] = [:]
        var recorded: [String: Origin] = [:]   // where a skill came from, whichever copy is shown
        let bases = Self.configBases()
        for root in Self.discoverRoots() {
            let lock = root.lock.map(Origin.records(in:)) ?? [:]
            let settings = ClaudeSettings(bases: bases, project: root.project)
            let dirs = (try? fm.contentsOfDirectory(at: root.installed,
                            includingPropertiesForKeys: [.isDirectoryKey],
                            options: [.skipsHiddenFiles])) ?? []
            for dir in dirs {
                let id = dir.lastPathComponent
                let md = dir.appendingPathComponent("SKILL.md")
                guard fm.fileExists(atPath: md.path) else { continue }
                let linked = root.enabled.map { fm.fileExists(atPath: $0.appendingPathComponent(id).path) } ?? true
                let enabled = linked && !settings.isOff(skill: id)
                if let record = lock[id], recorded[id] == nil { recorded[id] = record }
                // First root to hold a skill wins — but a disabled copy in a high-priority root
                // must not mask the same skill found enabled in a later one.
                if let existing = byId[id], existing.enabled || !enabled { continue }
                let frontmatter = Self.parseFrontmatter(md)
                let origin = recorded[id] ?? Origin.unrecorded(dir, project: root.project, clones: Self.clones)
                let files = (try? fm.contentsOfDirectory(atPath: dir.path))?.count ?? 1
                var installed: String?
                if let attrs = try? fm.attributesOfItem(atPath: dir.path), let d = attrs[.modificationDate] as? Date {
                    installed = dateFmt.string(from: d)
                }
                byId[id] = Skill(
                    id: id,
                    name: frontmatter.name ?? id,
                    description: frontmatter.description ?? "",
                    version: frontmatter.version,
                    source: origin.source,
                    category: Self.category(fromPath: origin.skillPath),
                    skillPath: origin.skillPath,
                    enabled: enabled,
                    fileCount: files,
                    installedAt: installed,
                    dirPath: dir.path,
                    creator: origin.creator,
                    needsCheck: origin.needsCheck,
                    removal: .files
                )
            }
        }
        // Plugins' skills are namespaced (`/<plugin>:<skill>`), so one never hides a standalone
        // skill of the same name.
        for plugin in bases.flatMap({ PluginScanner.installed(under: $0) }) {
            for dir in plugin.skillDirs {
                let md = dir.appendingPathComponent("SKILL.md")
                let frontmatter = Self.parseFrontmatter(md)
                let pathInPlugin = plugin.pathInPlugin(dir)
                // A frontmatter name replaces the folder's in the command, unless it can't be typed.
                let folder = pathInPlugin.isEmpty ? plugin.name : dir.lastPathComponent
                let command = frontmatter.name.flatMap { $0.isEmpty || $0.contains(" ") ? nil : $0 } ?? folder
                let id = plugin.name + ":" + command
                if let existing = byId[id], existing.enabled || !plugin.enabled { continue }
                byId[id] = Skill(
                    id: id,
                    name: frontmatter.name ?? folder,
                    description: frontmatter.description ?? "",
                    version: frontmatter.version ?? plugin.version,
                    source: plugin.repo ?? "local",
                    category: Self.category(fromPath: pathInPlugin),
                    skillPath: plugin.repoSkillPath(dir),
                    enabled: plugin.enabled,
                    fileCount: (try? fm.contentsOfDirectory(atPath: dir.path))?.count ?? 1,
                    installedAt: plugin.installedAt.map(dateFmt.string(from:)),
                    dirPath: dir.path,
                    creator: plugin.creator,
                    plugin: plugin.name,
                    ref: plugin.ref,
                    removal: plugin.removal
                )
            }
        }
        // What comes with Claude. A skill of the user's own replaces a built-in one of the same name.
        for skill in ClaudeSkillScanner.installed(configBases: bases) {
            if let existing = byId[skill.command], existing.enabled || !skill.enabled { continue }
            let frontmatter = skill.dir.map { Self.parseFrontmatter($0.appendingPathComponent("SKILL.md")) }
            let added = skill.dir.flatMap { try? fm.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date }
            byId[skill.command] = Skill(
                id: skill.command,
                name: skill.dir?.lastPathComponent ?? skill.command,
                description: frontmatter?.description ?? skill.description,
                version: frontmatter?.version,
                source: skill.source,
                category: "uncategorized",
                skillPath: "",
                enabled: skill.enabled,
                fileCount: skill.dir.flatMap { try? fm.contentsOfDirectory(atPath: $0.path).count } ?? 0,
                installedAt: added.map(dateFmt.string(from:)),
                dirPath: skill.dir?.path ?? "",
                creator: skill.byAnthropic ? Creator(login: "anthropics") : nil,
                preinstalled: skill.byAnthropic
            )
        }
        // By name, then by command: a plugin's skill can share its name with another one.
        skills = Self.withoutDoubles(Array(byId.values)).sorted { a, b in
            let order = a.name.localizedCaseInsensitiveCompare(b.name)
            return order == .orderedSame ? a.id < b.id : order == .orderedAscending
        }
    }

    /// The same skill can be here twice: copied into a project and also in a plugin, or in two of
    /// the sets that come with Claude. Shows one: a copy that's on, has files to read, and comes
    /// from a plugin (so it works in every project) goes first.
    private static func withoutDoubles(_ all: [Skill]) -> [Skill] {
        func rank(_ s: Skill) -> Int { (s.enabled ? 0 : 4) + (s.isOnDisk ? 0 : 2) + (s.plugin != nil ? 0 : 1) }
        return Dictionary(grouping: all, by: \.bareCommand).values.flatMap { namesakes -> [Skill] in
            var kept: [Skill] = []
            for skill in namesakes.sorted(by: { (rank($0), $0.id) < (rank($1), $1.id) }) {
                guard let i = kept.firstIndex(where: skill.isCopy(of:)) else { kept.append(skill); continue }
                if skill.isOnDisk { kept[i].otherCopies.append(skill.dirPath) }
                // A plugin knows who made the skill better than the project it was copied into.
                if skill.plugin != nil, kept[i].plugin == nil, skill.creator != nil { kept[i].creator = skill.creator }
            }
            return kept
        }
    }

    static func parseFrontmatter(_ url: URL) -> (name: String?, description: String?, version: String?) {
        var name: String?, desc: String?, version: String?
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return (name, desc, version) }
        let lines = text.components(separatedBy: "\n")
        guard let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---" else {
            return (name, desc, version)
        }
        var i = 1
        while i < lines.count {
            let line = lines[i]
            if line.trimmingCharacters(in: .whitespaces) == "---" { break }
            if !line.hasPrefix(" "), !line.hasPrefix("\t"), let colon = line.firstIndex(of: ":") {
                let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                let rawValue = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                if rawValue == "|" || rawValue == ">" {
                    var block: [String] = []
                    i += 1
                    while i < lines.count {
                        let l = lines[i]
                        if l.trimmingCharacters(in: .whitespaces) == "---" { break }
                        if l.hasPrefix(" ") || l.hasPrefix("\t") || l.trimmingCharacters(in: .whitespaces).isEmpty {
                            let t = l.trimmingCharacters(in: .whitespaces)
                            if !t.isEmpty { block.append(t) }
                            i += 1
                        } else { break }
                    }
                    assign(key, block.joined(separator: " "), &name, &desc, &version)
                    continue
                } else {
                    assign(key, rawValue, &name, &desc, &version)
                }
            }
            i += 1
        }
        return (name, desc, version)
    }

    private static func assign(_ key: String, _ value: String,
                               _ name: inout String?, _ desc: inout String?, _ version: inout String?) {
        let v = unquote(value)
        switch key {
        case "name": name = v
        case "description": desc = v
        case "version": version = v
        default: break
        }
    }

    private static func unquote(_ s: String) -> String {
        var t = s
        if t.count >= 2, (t.hasPrefix("\"") && t.hasSuffix("\"")) || (t.hasPrefix("'") && t.hasSuffix("'")) {
            t = String(t.dropFirst().dropLast())
        }
        return t
    }

    static func category(fromPath p: String) -> String {
        let parts = p.split(separator: "/").map(String.init).filter { $0 != "SKILL.md" && !$0.isEmpty }
        if parts.first == "skills" {
            let inner = Array(parts.dropFirst())
            if inner.count >= 2 { return inner[0] }
        }
        return "uncategorized"
    }
}

// MARK: - Filesystem watcher (auto-detect skill add/remove/modify via FSEvents)

final class SkillWatcher {
    private var stream: FSEventStreamRef?
    private let paths: [String]
    private let onChange: () -> Void
    private var debounce: DispatchWorkItem?

    init(paths: [String], onChange: @escaping () -> Void) {
        self.paths = paths
        self.onChange = onChange
    }

    func start() {
        let existing = paths.filter { FileManager.default.fileExists(atPath: $0) }
        guard !existing.isEmpty else { return }
        var context = FSEventStreamContext(version: 0,
                                           info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info = info else { return }
            Unmanaged<SkillWatcher>.fromOpaque(info).takeUnretainedValue().scheduleReload()
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
        guard let stream = FSEventStreamCreate(kCFAllocatorDefault, callback, &context,
                                               existing as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                                               0.3, flags) else { return }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, DispatchQueue.main)
        FSEventStreamStart(stream)
    }

    private func scheduleReload() {
        debounce?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onChange() }
        debounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    func stop() {
        if let stream = stream {
            FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream)
            self.stream = nil
        }
    }
}

// MARK: - Favorites (persisted pins — sort first everywhere)

final class Favorites {
    private let key = "favoriteSkillIDs"
    private(set) var ids: Set<String>
    var onChange: (() -> Void)?

    init() { ids = Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }

    func isFavorite(_ id: String) -> Bool { ids.contains(id) }

    func toggle(_ id: String) {
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        UserDefaults.standard.set(Array(ids), forKey: key)
        onChange?()
    }

    /// Drop skills that were deleted.
    func forget(_ gone: Set<String>) {
        guard !ids.isDisjoint(with: gone) else { return }
        ids.subtract(gone)
        UserDefaults.standard.set(Array(ids), forKey: key)
        onChange?()
    }

    /// Favorites first (alphabetical), then the rest (alphabetical).
    func ordered(_ skills: [Skill]) -> [Skill] {
        skills.sorted { a, b in
            let fa = ids.contains(a.id), fb = ids.contains(b.id)
            if fa != fb { return fa }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }
}

// MARK: - Folders (persisted DISPLAY-ONLY organization overlay; never touches Claude config)

final class FolderStore {
    struct Node: Codable, Equatable {
        var id: String
        var name: String
        var parent: String?      // nil only for root
        var folders: [String]    // child folder ids (ordered)
        var skills: [String]     // skill ids placed here (ordered)
        var autoCreator: String? = nil  // non-nil => auto-folder grouping one creator's skills
        var creatorLogin: String?       // that creator's GitHub account, whose avatar the folder wears
        var showInMenuBar: Bool = false // user opted this folder into the menu-bar popover
    }

    private(set) var nodes: [String: Node] = [:]
    let rootId = "root"
    var onChange: (() -> Void)?
    weak var undoManager: UndoManager?
    private let key = "folderTreeV1"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([String: Node].self, from: data) {
            nodes = decoded
        }
        if nodes[rootId] == nil {
            nodes[rootId] = Node(id: rootId, name: "All Skills", parent: nil, folders: [], skills: [])
        }
    }

    private func persist(notify: Bool = true) {
        if let data = try? JSONEncoder().encode(nodes) { UserDefaults.standard.set(data, forKey: key) }
        if notify { onChange?() }
    }

    /// Run a mutation, register an undo that restores the whole tree, and persist —
    /// only if anything actually changed.
    private func apply(_ name: String, _ change: () -> Void) {
        let before = nodes
        change()
        guard nodes != before else { return }
        registerUndo(restoring: before, name: name)
        persist()
    }

    private func registerUndo(restoring before: [String: Node], name: String) {
        undoManager?.registerUndo(withTarget: self) { store in
            let current = store.nodes
            store.nodes = before
            store.registerUndo(restoring: current, name: name)   // makes it redoable
            store.persist()
        }
        undoManager?.setActionName(name)
    }

    // --- reads ---
    func node(_ id: String) -> Node? { nodes[id] }
    func childFolders(of id: String) -> [Node] { (nodes[id]?.folders ?? []).compactMap { nodes[$0] } }
    func skillIds(in id: String) -> [String] { nodes[id]?.skills ?? [] }
    /// Every real folder in the tree (root excluded), name-sorted — for global search.
    func allFolders() -> [Node] {
        nodes.values.filter { $0.id != rootId }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func path(to id: String) -> [Node] {
        var out: [Node] = []
        var cur: String? = id
        while let c = cur, let n = nodes[c] { out.insert(n, at: 0); cur = n.parent }
        return out
    }

    func isDescendant(_ candidate: String, of ancestor: String) -> Bool {
        var cur: String? = candidate
        while let c = cur { if c == ancestor { return true }; cur = nodes[c]?.parent }
        return false
    }

    // --- mutations (each registers undo via apply) ---
    @discardableResult
    func createFolder(name: String, in parentId: String) -> String? {
        guard nodes[parentId] != nil else { return nil }
        let id = "f-" + UUID().uuidString.prefix(8)
        apply("New Folder") {
            nodes[id] = Node(id: id, name: name, parent: parentId, folders: [], skills: [])
            nodes[parentId]?.folders.append(id)
        }
        return id
    }

    func rename(_ id: String, to name: String) {
        guard id != rootId, nodes[id] != nil, !name.isEmpty else { return }
        apply("Rename Folder") { nodes[id]?.name = name }
    }

    func deleteFolder(_ id: String) {
        guard id != rootId, let n = nodes[id], let p = n.parent else { return }
        apply("Delete Folder") {
            for sid in n.skills where !(nodes[p]?.skills.contains(sid) ?? true) { nodes[p]?.skills.append(sid) }
            for cf in n.folders { nodes[cf]?.parent = p; nodes[p]?.folders.append(cf) }
            nodes[p]?.folders.removeAll { $0 == id }
            nodes[id] = nil
        }
    }

    func moveFolder(_ id: String, to newParent: String) {
        guard id != rootId, id != newParent, let oldP = nodes[id]?.parent, nodes[newParent] != nil,
              !isDescendant(newParent, of: id) else { return }
        apply("Move Folder") {
            nodes[oldP]?.folders.removeAll { $0 == id }
            nodes[id]?.parent = newParent
            nodes[newParent]?.folders.append(id)
        }
    }

    func moveSkill(_ skillId: String, from: String, to: String) {
        guard from != to else { return }
        apply("Move Skill") {
            nodes[from]?.skills.removeAll { $0 == skillId }
            if !(nodes[to]?.skills.contains(skillId) ?? true) { nodes[to]?.skills.append(skillId) }
        }
    }

    func copySkill(_ skillId: String, to: String) {
        apply("Copy Skill") {
            if !(nodes[to]?.skills.contains(skillId) ?? true) { nodes[to]?.skills.append(skillId) }
        }
    }

    /// Keep the overlay consistent with what's actually installed (called on every reload).
    func syncInstalled(_ installed: Set<String>) {
        var changed = false
        for (k, var n) in nodes {
            let before = n.skills.count
            n.skills.removeAll { !installed.contains($0) }
            if n.skills.count != before { nodes[k] = n; changed = true }
        }
        let placed = Set(nodes.values.flatMap { $0.skills })
        for sid in installed where !placed.contains(sid) {
            nodes[rootId]?.skills.append(sid); changed = true
        }
        if changed { persist(notify: false) }
    }

    /// Group skills under their creator, however they were installed: a creator's plugin skills
    /// and standalone ones share a folder. Only when the grouping is meaningful: the skill must be
    /// attributable (a plugin's and Claude's own are, by Claude's records; any other needs its
    /// `owner/repo` source VERIFIED to exist on GitHub) AND its creator must have ≥2 installed
    /// skills. Skills whose GitHub page can't be confirmed, `local`, sourceless, and singletons
    /// stay loose at root. Only skills at root are touched — anything the user filed is left
    /// alone. Auto-folders that stop being valid are dissolved. Runs on every reload (+ again
    /// as background GitHub verification resolves).
    func autoCategorize(_ installed: [Skill], isVerified: (Skill) -> Bool) {
        var changed = false
        let attributed = installed.compactMap { s in s.folderCreator.flatMap { isVerified(s) ? (s.id, $0) : nil } }
        let keyOf = Dictionary(attributed.map { ($0.0, $0.1.key) }, uniquingKeysWith: { a, _ in a })
        // creators with ≥2 skills, by key; the GitHub account names the folder when one is known
        let valid = Dictionary(grouping: attributed.map { $0.1 }, by: \.key)
            .filter { $0.value.count >= 2 }
            .compactMapValues { same in same.first { $0.login != nil } ?? same.first }

        // dissolve auto-folders whose creator is no longer valid → skills back to root
        for (id, n) in nodes where n.autoCreator.map({ valid[Creator.key($0)] == nil }) ?? false {
            for sid in n.skills where !(nodes[rootId]?.skills.contains(sid) ?? true) { nodes[rootId]?.skills.append(sid) }
            for cf in n.folders { nodes[cf]?.parent = rootId; nodes[rootId]?.folders.append(cf) }
            nodes[rootId]?.folders.removeAll { $0 == id }
            nodes[id] = nil
            changed = true
        }

        // a creator first known by name gets their account's name and avatar once it's known
        // (and the other way round), unless the user renamed the folder
        for (id, n) in nodes {
            guard let old = n.autoCreator, let creator = valid[Creator.key(old)], n.creatorLogin != creator.login else { continue }
            if n.name == old { nodes[id]?.name = creator.name }
            nodes[id]?.autoCreator = creator.name
            nodes[id]?.creatorLogin = creator.login
            changed = true
        }

        func autoFolderId(for creator: Creator) -> String {
            if let existing = nodes.values.first(where: { $0.autoCreator.map(Creator.key) == creator.key }) { return existing.id }
            let id = "auto-" + UUID().uuidString.prefix(8)
            nodes[id] = Node(id: id, name: creator.name, parent: rootId, folders: [], skills: [],
                             autoCreator: creator.name, creatorLogin: creator.login)
            nodes[rootId]?.folders.append(id)
            changed = true
            return id
        }

        for sid in (nodes[rootId]?.skills ?? []) {
            guard let creator = keyOf[sid].flatMap({ valid[$0] }) else { continue }   // singletons/local stay at root
            let fid = autoFolderId(for: creator)
            nodes[rootId]?.skills.removeAll { $0 == sid }
            if !(nodes[fid]?.skills.contains(sid) ?? true) { nodes[fid]?.skills.append(sid) }
            changed = true
        }

        // drop auto-folders that ended up empty
        for (id, n) in nodes where n.autoCreator != nil && n.skills.isEmpty && n.folders.isEmpty {
            if let p = n.parent { nodes[p]?.folders.removeAll { $0 == id } }
            nodes[id] = nil
            changed = true
        }
        if changed { persist(notify: false) }
    }

    // --- menu-bar opt-in (folders are hidden from the popover until the user adds them) ---
    func showsInMenuBar(_ id: String) -> Bool { nodes[id]?.showInMenuBar ?? false }

    func setShowInMenuBar(_ id: String, _ on: Bool) {
        guard id != rootId, nodes[id] != nil else { return }
        apply(on ? "Add to Menu Bar" : "Remove from Menu Bar") { nodes[id]?.showInMenuBar = on }
    }

    /// Folders the user has opted into the menu-bar popover (flat, alphabetical).
    func menuBarFolders() -> [Node] {
        nodes.values.filter { $0.showInMenuBar }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

// A row in the folder-navigating grid: a sub-folder or a skill.
// The special "Favorites" folder is virtual (not a real FolderStore.Node) — it gathers
// every favorited skill and is shown first on the home grid with a distinct look.
let favoritesFolderId = "__favorites__"
