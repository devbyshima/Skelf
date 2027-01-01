// The skills that come with Claude: the ones Anthropic adds to the Claude app and to claude.ai
// accounts (PDF, Word, slides, …), and the ones built into Claude Code itself.

import Foundation

struct ClaudeSkill {
    /// What follows the slash.
    let command: String
    let description: String
    let enabled: Bool
    /// Its folder; nil for a skill built into Claude Code, which has no SKILL.md on disk.
    let dir: URL?
    /// Where it comes from, in words.
    let source: String
    /// False for a skill the user made on claude.ai, which arrives the same way.
    let byAnthropic: Bool
}

enum ClaudeSkillScanner {
    private typealias JSON = [String: Any]

    static func installed(configBases: [URL]) -> [ClaudeSkill] {
        let settings = ClaudeSettings(bases: configBases)
        var out: [ClaudeSkill] = []
        for list in lists(configBases: configBases) {
            for row in json(list.manifest)?["skills"] as? [JSON] ?? [] {
                guard let name = row["name"] as? String, !name.contains("/") else { continue }
                let dir = list.skills.appendingPathComponent(name)
                guard FileManager.default.fileExists(atPath: dir.appendingPathComponent("SKILL.md").path) else { continue }
                // Claude Code reserves this prefix for these skills, so it works even when
                // another skill has the same name.
                let command = "anthropic-skills:" + name
                out.append(ClaudeSkill(
                    command: command,
                    description: row["description"] as? String ?? "",
                    enabled: (row["enabled"] as? Bool ?? true) && !settings.isOff(skill: command) && !settings.isOff(skill: name),
                    dir: dir,
                    source: list.source,
                    byAnthropic: row["creatorType"] as? String == "anthropic"
                        || (row["source"] as? String ?? "").hasPrefix("anthropic")))
            }
        }
        if hasClaudeCode(configBases) {
            let allOff = settings.isSet("disableBundledSkills")
            out += builtIn.map {
                ClaudeSkill(command: $0.key, description: $0.value, enabled: !allOff && !settings.isOff(skill: $0.key),
                            dir: nil, source: "Claude Code", byAnthropic: true)
            }
        }
        return out
    }

    /// The files that list them, for the watcher.
    static func recordFiles(configBases: [URL]) -> [URL] { lists(configBases: configBases).map(\.manifest) }

    private struct List { let manifest: URL; let skills: URL; let source: String }

    /// Every list of Claude's skills on this Mac: the Claude app keeps one per account, and Claude
    /// Code another for the claude.ai account it's signed in to.
    private static func lists(configBases: [URL]) -> [List] {
        let app = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/local-agent-mode-sessions/skills-plugin")
        let fromApp = children(app).flatMap(children).map {
            List(manifest: $0.appendingPathComponent("manifest.json"), skills: $0.appendingPathComponent("skills"), source: "Claude app")
        }
        let synced = configBases.flatMap { children($0.appendingPathComponent("skills/synced")) }.map {
            List(manifest: $0.appendingPathComponent("manifest.json"), skills: $0, source: "claude.ai")
        }
        return (fromApp + synced).filter { FileManager.default.fileExists(atPath: $0.manifest.path) }
    }

    /// Claude Code writes `.claude.json` the first time it runs: in the home folder, or in the
    /// config folder when that has been moved.
    private static func hasClaudeCode(_ configBases: [URL]) -> Bool {
        ([FileManager.default.homeDirectoryForCurrentUser] + configBases)
            .contains { FileManager.default.fileExists(atPath: $0.appendingPathComponent(".claude.json").path) }
    }

    /// Claude Code's own skills live inside its program file, so they're listed here by hand, in
    /// our words. To refresh after a Claude Code release, compare with the "Skill" entries at
    /// code.claude.com/docs/en/commands, or with the `skills` its first line of output names:
    ///
    ///     CLAUDE_CONFIG_DIR=$(mktemp -d) claude -p hi --output-format stream-json --verbose
    private static let builtIn: [String: String] = [
        "batch": "Make one large change across a codebase, split into pieces that run in parallel.",
        "claude-api": "Reference for building with the Claude API, its SDKs and model upgrades.",
        "claude-approvals": "Write, explain or tune the policy for which pull requests Claude may approve.",
        "code-review": "Review your changes, a pull request or a branch for bugs.",
        "dataviz": "Design guidance for charts, graphs and dashboards.",
        "debug": "Turn on debug logging and find out what is going wrong in a session.",
        "deep-research": "Research a question across many sources and get a report with citations.",
        "design-sync": "Publish a repo's React design system to claude.ai.",
        "doctor": "Check your Claude Code setup and fix what it finds.",
        "eval-builder": "Test how well code review does on a repo's past bugs, and tune it.",
        "fewer-permission-prompts": "Find the safe commands you keep approving and allow them for the project.",
        "loop": "Run a prompt or command again and again while the session stays open.",
        "plugin-authoring": "Make a mod that changes how Claude Code looks or behaves.",
        "run": "Start a project's app and see a change working.",
        "run-skill-generator": "Write a project skill that teaches Claude to build, start and use the app.",
        "schedule": "Create and manage tasks that a cloud agent runs on a schedule.",
        "ship": "Commit, push, open a pull request, review it and watch it until it merges.",
        "simplify": "Clean up the code you changed, without hunting for bugs.",
        "steward": "Watch an open pull request and fix failing checks and review comments.",
        "update-config": "Describe a settings change and Claude edits settings.json.",
        "verify": "Prove a change works by running the app and watching what happens.",
        "workflow-authoring": "Reference for writing workflow scripts that run several agents."
    ]

    private static func children(_ dir: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
    }

    private static func json(_ url: URL) -> JSON? {
        (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? JSON
    }
}
