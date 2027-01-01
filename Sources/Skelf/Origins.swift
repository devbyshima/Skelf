// Where a skill outside any plugin came from: the `npx skills` installer's records when they
// mention it, and otherwise what its files say.

import Foundation

struct Origin {
    /// `owner/repo`, the site it was installed from, "Xcode", or "local".
    var source = "local"
    /// Its SKILL.md inside that repo; "" when there isn't one.
    var skillPath = ""
    var creator: Creator?
    /// Only the installer's record names the repo, so its page is checked before a folder is made.
    var needsCheck = false

    /// Everything a `skills-lock.json` (or the installer's global `.skill-lock.json`) recorded.
    static func records(in lock: URL) -> [String: Origin] {
        let root = (try? Data(contentsOf: lock)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        return (root?["skills"] as? [String: Any] ?? [:]).compactMapValues { value in
            guard let record = value as? [String: Any] else { return nil }
            let source = record["source"] as? String ?? "local"
            // A skill published on a website has the site's name where a repo would be.
            let isSite = record["sourceType"] as? String == "well-known"
            return Origin(source: source,
                          skillPath: record["skillPath"] as? String ?? "",
                          creator: isSite ? Creator(author: source) : owner(of: source),
                          needsCheck: !isSite)
        }
    }

    /// The origin of a skill nobody recorded. `clones` are the repos on this Mac that publish skills.
    static func unrecorded(_ dir: URL, project: URL?, clones: [URL]) -> Origin {
        let md = dir.appendingPathComponent("SKILL.md"), fm = FileManager.default
        if xcodeSkills.contains(dir.lastPathComponent), !fm.isWritableFile(atPath: md.path) {
            return Origin(source: "Xcode", creator: Creator(name: "Apple", login: "apple"))
        }
        for clone in clones {
            let path = "skills/\(dir.lastPathComponent)/SKILL.md"
            if fm.contentsEqual(atPath: md.path, andPath: clone.appendingPathComponent(path).path),
               let repo = githubRepo(at: clone) {
                return Origin(source: repo, skillPath: path, creator: owner(of: repo))
            }
        }
        // Part of a project: it's the project's own, unless its licence names someone else.
        var origin = Origin()
        if let root = project.flatMap(gitRoot(above:)), let repo = githubRepo(at: root) {
            origin.source = repo
            origin.skillPath = String(md.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1))
            origin.creator = owner(of: repo)
        }
        if let holder = copyrightHolder(in: dir) { origin.creator = Creator(author: holder) }
        return origin
    }

    /// What `xcrun agent skills export` writes, always as read-only files. Kept by hand: Xcode
    /// stores them under no common name.
    private static let xcodeSkills: Set<String> = [
        "adopt-c-bounds-safety", "app-intents-specialist", "app-intents-whats-new-27", "app-resizability",
        "audit-xcode-security-settings", "building-document-based-swiftui-applications", "device-interaction",
        "modernize-tests", "swiftui-specialist", "swiftui-whats-new-27", "xctrace"
    ]

    private static func owner(of source: String) -> Creator? {
        guard source.contains("/") else { return nil }
        return source.split(separator: "/").first.map { Creator(login: String($0)) }
    }

    /// The nearest folder holding a `.git`, from `dir` up to (never including) the home folder.
    private static func gitRoot(above dir: URL) -> URL? {
        let fm = FileManager.default, home = fm.homeDirectoryForCurrentUser.standardizedFileURL.path
        var dir = dir.standardizedFileURL
        while dir.path != home, dir.path != "/" {
            if fm.fileExists(atPath: dir.appendingPathComponent(".git").path) { return dir }
            dir.deleteLastPathComponent()
        }
        return nil
    }

    /// The GitHub repo a checkout's `origin` points at.
    private static func githubRepo(at root: URL) -> String? {
        var git = root.appendingPathComponent(".git")
        // In a linked worktree `.git` is a file that points into the main checkout's folder.
        if let link = try? String(contentsOf: git, encoding: .utf8), link.hasPrefix("gitdir: ") {
            let path = link.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines)
            git = URL(fileURLWithPath: path.components(separatedBy: "/worktrees/")[0], relativeTo: root)
        }
        guard let config = try? String(contentsOf: git.appendingPathComponent("config"), encoding: .utf8) else { return nil }
        return firstMatch(#"\[remote "origin"\][^\[]*?\burl\s*=\s*(\S+)"#, in: config).flatMap(PluginScanner.githubRepo)
    }

    /// Who the licence beside a SKILL.md belongs to ("Copyright (c) 2026 Name").
    private static func copyrightHolder(in dir: URL) -> String? {
        ["LICENSE", "LICENSE.md", "LICENSE.txt"].lazy
            .compactMap { try? String(contentsOf: dir.appendingPathComponent($0), encoding: .utf8) }
            .compactMap { firstMatch(#"(?im)^\W*copyright\s+(?:\(c\)|©)?\s*\d{4}[\d\s,–-]*(?:by\s+)?([^\d\n<(]+?)[.\s]*(?:[<(].*)?$"#, in: $0) }
            .first { !$0.contains("Free Software Foundation") }   // the GPL's own text, not the skill's author
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}
