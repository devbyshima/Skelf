// Installed Claude Code plugins: which ones are installed and on, the skills each one loads, and
// who made it. Read from Claude's own records, so a marketplace's catalogue (a clone of every
// plugin it offers) is never mistaken for what is installed.

import Foundation

/// Who made a skill. `login` is their GitHub account, when it's known.
struct Creator: Hashable {
    let name: String
    let login: String?

    init(name: String, login: String?) { self.name = name; self.login = login }
    init(login: String) { name = login; self.login = login }
    init(author: String) { name = author; login = nil }

    /// Equal for the same creator written differently: a plugin's author "Emil Kowalski" and the
    /// GitHub account `emilkowalski`.
    var key: String { Self.key(name) }
    static func key(_ name: String) -> String {
        let key = String(name.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
        return key.isEmpty ? name : key
    }
}

/// What Claude Code's settings files say, most authoritative first: managed settings, then the
/// project's own (for something installed in a project), then the user's.
struct ClaudeSettings {
    private let files: [[String: Any]]

    init(bases: [URL], project: URL? = nil) {
        let urls = [URL(fileURLWithPath: "/Library/Application Support/ClaudeCode/managed-settings.json")]
            + (project.map(Self.files(ofProject:)) ?? [])
            + bases.map { $0.appendingPathComponent("settings.json") }
        files = urls.compactMap { url in
            (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        }
    }

    static func files(ofProject dir: URL) -> [URL] {
        ["settings.local.json", "settings.json"].map { dir.appendingPathComponent(".claude/" + $0) }
    }

    func isSet(_ flag: String) -> Bool { files.lazy.compactMap { $0[flag] as? Bool }.first ?? false }

    /// Whether `enabledPlugins` turns a plugin on or off; nil when nothing mentions it.
    func pluginSetting(_ id: String) -> Bool? { entry("enabledPlugins", id) as? Bool }

    /// Whether `skillOverrides` turns a skill off. Its other values only limit what Claude sees.
    func isOff(skill name: String) -> Bool { entry("skillOverrides", name) as? String == "off" }

    /// The files merge name by name, so the first one that mentions `name` decides.
    private func entry(_ key: String, _ name: String) -> Any? {
        files.lazy.compactMap { ($0[key] as? [String: Any])?[name] }.first
    }
}

struct InstalledPlugin {
    /// The first half of its slash commands: `/<name>:<skill>`.
    let name: String
    let version: String?
    let enabled: Bool
    let installedAt: Date?
    /// Every directory holding a SKILL.md that Claude Code loads for this plugin.
    let skillDirs: [URL]
    let root: URL
    /// The `owner/repo` its files come from, when that's GitHub.
    let repo: String?
    /// The plugin's folder inside `repo` ("" = the top); nil when it isn't known.
    let repoPath: String?
    /// The commit it was installed from, or HEAD.
    let ref: String
    let creator: Creator?
    /// Nil for one that can't be uninstalled from here: claude.ai, or the company, would put it back.
    var removal: SkillRemoval?

    /// A skill's SKILL.md path inside `repo`; "" when the plugin's place in the repo isn't known.
    func repoSkillPath(_ dir: URL) -> String {
        guard let repoPath = repoPath else { return "" }
        return [repoPath, pathInPlugin(dir), "SKILL.md"].filter { !$0.isEmpty }.joined(separator: "/")
    }

    /// `skills/engineering/tdd` for a skill's directory; "" for the plugin's own root.
    func pathInPlugin(_ dir: URL) -> String {
        let base = root.standardizedFileURL.path, path = dir.standardizedFileURL.path
        return path.hasPrefix(base + "/") ? String(path.dropFirst(base.count + 1)) : ""
    }
}

enum PluginScanner {
    private typealias JSON = [String: Any]

    /// Every plugin installed under a Claude config base, whatever its scope.
    static func installed(under base: URL) -> [InstalledPlugin] {
        let dir = pluginsDir(base)
        let records = json(dir.appendingPathComponent("installed_plugins.json"))?["plugins"] as? JSON ?? [:]
        let marketplaces = json(dir.appendingPathComponent("known_marketplaces.json")) ?? [:]
        var catalogues: [String: JSON] = [:]   // marketplace name → its marketplace.json
        var out: [InstalledPlugin] = []
        for (id, value) in records.sorted(by: { $0.key < $1.key }) {
            // One record per scope (older files hold a single record instead of a list).
            let installs = value as? [JSON] ?? (value as? JSON).map { [$0] } ?? []
            guard !installs.isEmpty else { continue }
            let at = id.lastIndex(of: "@")
            let entryName = at.map { String(id[..<$0]) } ?? id
            let marketName = at.map { String(id[id.index(after: $0)...]) } ?? ""
            let known = marketplaces[marketName] as? JSON
            if catalogues[marketName] == nil {
                catalogues[marketName] = (known?["installLocation"] as? String).flatMap { catalogue(at: $0) } ?? [:]
            }
            let market = Marketplace(source: known?["source"] as? JSON, catalogue: catalogues[marketName] ?? [:])
            for install in installs {
                guard let path = install["installPath"] as? String else { continue }
                let root = URL(fileURLWithPath: path)
                let project = (install["projectPath"] as? String).map { URL(fileURLWithPath: $0) }
                if var plugin = read(root: root, entryName: entryName, market: market,
                                     sha: install["gitCommitSha"] as? String,
                                     version: install["version"] as? String,
                                     installedAt: (install["installedAt"] as? String).flatMap(date),
                                     setting: ClaudeSettings(bases: [base], project: project).pluginSetting(id)) {
                    let scope = install["scope"] as? String ?? "user"
                    if scope != "managed" { plugin.removal = .plugin(id: id, scope: scope, project: project, base: base) }
                    out.append(plugin)
                }
            }
        }
        return out + synced(under: base)
    }

    /// The files that say what's installed and on, for the watcher.
    static func recordFiles(under base: URL) -> [URL] {
        [pluginsDir(base).appendingPathComponent("installed_plugins.json"), base.appendingPathComponent("settings.json")]
            + syncedBuckets(under: base).map { $0.appendingPathComponent("manifest.json") }
    }

    private static func pluginsDir(_ base: URL) -> URL {
        if let dir = ProcessInfo.processInfo.environment["CLAUDE_CODE_PLUGIN_CACHE_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: (dir as NSString).expandingTildeInPath)
        }
        return base.appendingPathComponent("plugins")
    }

    // MARK: Plugins synced from claude.ai

    private static func syncedBuckets(under base: URL) -> [URL] {
        let dir = base.appendingPathComponent("plugins/synced")
        return ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil,
                                                              options: [.skipsHiddenFiles])) ?? [])
            .filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("manifest.json").path) }
    }

    /// Plugins added on claude.ai: a `manifest.json` names the current ones, and each later
    /// generation of a plugin sits in `<name>~g<generation>`, beside the ones it replaces.
    private static func synced(under base: URL) -> [InstalledPlugin] {
        syncedBuckets(under: base).flatMap { bucket -> [InstalledPlugin] in
            let rows = json(bucket.appendingPathComponent("manifest.json"))?["plugins"] as? [JSON] ?? []
            return rows.compactMap { row in
                guard let name = row["name"] as? String, !name.contains("/") else { return nil }
                let current = bucket.appendingPathComponent("\(name)~g\(row["generation"] as? Int ?? 1)")
                let root = isDirectory(current) ? current : bucket.appendingPathComponent(name)
                return read(root: root, entryName: name, market: Marketplace(source: nil, catalogue: [:]),
                            sha: nil, version: row["version"] as? String,
                            installedAt: (row["createdAt"] as? String).flatMap(date),
                            setting: ClaudeSettings(bases: [base]).pluginSetting(name + "@synced"))
            }
        }
    }

    // MARK: One plugin

    private struct Marketplace {
        let source: JSON?      // where the marketplace itself was added from
        let catalogue: JSON    // its marketplace.json

        var repo: String? { (source?["repo"] as? String ?? source?["url"] as? String).flatMap(githubRepo) }
        var owner: String? { (catalogue["owner"] as? JSON)?["name"] as? String }
        func entry(_ name: String) -> JSON? {
            (catalogue["plugins"] as? [JSON])?.first { $0["name"] as? String == name }
        }
    }

    private static func read(root: URL, entryName: String, market: Marketplace, sha: String?,
                             version: String?, installedAt: Date?, setting: Bool?) -> InstalledPlugin? {
        guard isDirectory(root) else { return nil }
        let manifest = json(root.appendingPathComponent(".claude-plugin/plugin.json"))
        let entry = market.entry(entryName)
        let origin = origin(entry: entry, market: market)
        let declaredRepo = [manifest, entry].lazy.compactMap { ($0?["repository"] as? String).flatMap(githubRepo) }.first
        let homeRepo = [manifest, entry].lazy.compactMap { ($0?["homepage"] as? String).flatMap(githubRepo) }.first
        return InstalledPlugin(
            name: manifest?["name"] as? String ?? entryName,
            version: version ?? manifest?["version"] as? String,
            enabled: setting ?? entry?["defaultEnabled"] as? Bool ?? manifest?["defaultEnabled"] as? Bool ?? true,
            installedAt: installedAt,
            skillDirs: skillDirs(root: root, manifest: manifest, entry: entry),
            root: root,
            repo: origin?.repo ?? declaredRepo ?? homeRepo,
            repoPath: origin?.path,
            ref: origin == nil ? "HEAD" : sha ?? "HEAD",
            creator: creator(manifest: manifest, entry: entry, market: market, origin: origin,
                             declaredRepo: declaredRepo ?? (origin == nil ? homeRepo : nil))
        )
    }

    private struct Origin { let repo: String; let path: String; let inMarketplace: Bool }

    /// Where a plugin's files were fetched from, per its marketplace entry.
    private static func origin(entry: JSON?, market: Marketplace) -> Origin? {
        if let path = entry?["source"] as? String {
            // A path inside the marketplace's own repo. A bare name sits under `pluginRoot`.
            guard let repo = market.repo else { return nil }
            let pluginRoot = (market.catalogue["metadata"] as? JSON)?["pluginRoot"] as? String
            let bare = path != "." && !path.contains("/")
            return Origin(repo: repo, path: tidy(bare ? (pluginRoot ?? "") + "/" + path : path), inMarketplace: true)
        }
        guard let source = entry?["source"] as? JSON,
              ["github", "url", "git-subdir"].contains(source["source"] as? String ?? ""),
              let repo = (source["repo"] as? String ?? source["url"] as? String).flatMap(githubRepo) else { return nil }
        return Origin(repo: repo, path: tidy(source["path"] as? String ?? ""), inMarketplace: false)
    }

    /// Whoever the plugin belongs to. Its own repo says so best. One that lives inside a
    /// marketplace's repo can be somebody else's, so there the named author counts, and the repo's
    /// owner only when the author is the marketplace itself (or nobody is named).
    private static func creator(manifest: JSON?, entry: JSON?, market: Marketplace, origin: Origin?,
                                declaredRepo: String?) -> Creator? {
        func owner(_ repo: String) -> Creator { Creator(login: String(repo.prefix { $0 != "/" })) }
        if let origin = origin, !origin.inMarketplace { return owner(origin.repo) }
        let authors = [manifest, entry].compactMap { $0?["author"] }
        let name = authors.lazy.compactMap { ($0 as? JSON)?["name"] as? String ?? $0 as? String }.first { !$0.isEmpty }
        if let login = authors.lazy.compactMap({ (($0 as? JSON)?["url"] as? String).flatMap(githubLogin) }).first {
            return Creator(login: login)
        }
        if let declared = declaredRepo, declared != origin?.repo { return owner(declared) }
        let byMarketplace = name.map { Creator.key($0) == market.owner.map(Creator.key) } ?? (origin != nil)
        if byMarketplace, let repo = market.repo { return owner(repo) }
        return name.map { Creator(author: $0) }
    }

    /// The skill directories Claude Code loads: `skills/*` plus any the manifest or the marketplace
    /// entry lists, each either one skill or a folder of them. A plugin that is its whole
    /// marketplace and lists its skills loads only those; one with neither is a single skill.
    private static func skillDirs(root: URL, manifest: JSON?, entry: JSON?) -> [URL] {
        func list(_ value: Any?) -> [String] { value as? [String] ?? (value as? String).map { [$0] } ?? [] }
        let entryPaths = list(entry?["skills"])
        let listed = list(manifest?["skills"]) + entryPaths
        let isMarketplaceRoot = (entry?["source"] as? String).map { tidy($0).isEmpty } ?? false
        let scansDefault = !(isMarketplaceRoot && !entryPaths.isEmpty)
        let rootPath = root.standardizedFileURL.path
        var seen = Set<String>(), out: [URL] = []
        func add(_ dir: URL) {
            if hasSkill(dir), seen.insert(dir.standardizedFileURL.path).inserted { out.append(dir) }
        }
        for path in (scansDefault ? ["skills"] : []) + listed {
            let dir = root.appendingPathComponent(path).standardizedFileURL
            guard dir.path == rootPath || dir.path.hasPrefix(rootPath + "/") else { continue }   // never outside the plugin
            if hasSkill(dir) { add(dir); continue }
            let children = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil,
                                                                         options: [.skipsHiddenFiles])) ?? []
            children.forEach(add)
        }
        if listed.isEmpty, !isDirectory(root.appendingPathComponent("skills")) { add(root) }
        return out
    }

    // MARK: Small helpers

    /// `owner/repo` from any way of writing a GitHub repo: a web, git or ssh URL, or the shorthand.
    static func githubRepo(_ text: String) -> String? {
        var rest = text.trimmingCharacters(in: .whitespaces)
        if let host = rest.range(of: #"^(git\+)?((https?|ssh|git)://)?([^@/]+@)?(www\.)?github\.com[/:]"#,
                                 options: [.regularExpression, .caseInsensitive]) {
            rest = String(rest[host.upperBound...])
        } else if rest.contains(":") || rest.split(separator: "/").count != 2 {
            return nil
        }
        rest = String(rest.prefix { $0 != "?" && $0 != "#" })
        let parts = rest.split(separator: "/").map(String.init)
        guard parts.count >= 2, isLogin(parts[0]) else { return nil }
        let repo = parts[1].hasSuffix(".git") ? String(parts[1].dropLast(4)) : parts[1]
        return repo.isEmpty ? nil : parts[0] + "/" + repo
    }

    /// The account in a GitHub profile URL (`https://github.com/<login>`).
    private static func githubLogin(_ text: String) -> String? {
        guard let url = URL(string: text), ["github.com", "www.github.com"].contains(url.host?.lowercased() ?? "") else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        return parts.count == 1 && isLogin(parts[0]) ? parts[0] : nil
    }

    private static func isLogin(_ s: String) -> Bool {
        s.range(of: "^[A-Za-z0-9][A-Za-z0-9_-]*$", options: .regularExpression) != nil
    }

    /// `./plugins/warp/` → `plugins/warp`.
    private static func tidy(_ path: String) -> String {
        path.split(separator: "/").filter { $0 != "." }.joined(separator: "/")
    }

    private static func catalogue(at path: String) -> JSON? {
        let url = URL(fileURLWithPath: path)
        return json(isDirectory(url) ? url.appendingPathComponent(".claude-plugin/marketplace.json") : url)
    }

    private static func date(_ text: String) -> Date? {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    private static func json(_ url: URL) -> JSON? {
        (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? JSON
    }

    private static func hasSkill(_ dir: URL) -> Bool {
        FileManager.default.fileExists(atPath: dir.appendingPathComponent("SKILL.md").path)
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }
}
