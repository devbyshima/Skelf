// Deleting a skill: its folder and every link to it go to the Trash, and its entries leave the
// installer's records and Claude Code's settings. A plugin's skill can't go alone (the next update
// would bring it back), so that uninstalls the plugin, through Claude Code itself.

import AppKit

/// How a skill can be deleted. What comes with Claude, or from a claude.ai account, can't be.
enum SkillRemoval: Hashable {
    case files
    case plugin(id: String, scope: String, project: URL?, base: URL)

    /// Names what it does, for the menu item and the button that start it.
    var title: String {
        switch self {
        case .files: return "Delete Skill"
        case .plugin: return "Uninstall Plugin"
        }
    }
}

enum SkillRemover {
    /// Asks first. `done` gets the skills that are gone, on the main thread.
    static func confirm(_ skill: Skill, among all: [Skill], done: @escaping ([Skill]) -> Void) {
        switch skill.removal {
        case .files: confirmFiles(skill, done)
        case .plugin(let id, let scope, let project, let base):
            let gone = all.filter { $0.removal == skill.removal }
            // A plugin can be installed for the user and for projects, each on its own.
            let stays = PluginScanner.installed(under: base).compactMap(\.removal).filter {
                if case .plugin(id, _, _, _) = $0 { return $0 != skill.removal } else { return false }
            }
            confirmPlugin(skill, gone, stays) {
                uninstall(id, scope: scope, project: project, base: base) { done(stays.isEmpty ? gone : []) }
            }
        case nil: break
        }
    }

    // MARK: Files

    private static func confirmFiles(_ skill: Skill, _ done: ([Skill]) -> Void) {
        let (places, mentions, namesakes) = traces(of: skill)
        guard !places.isEmpty else { return }
        var text = (places.count == 1 ? "This moves" : "These move") + " to the Trash:\n" + list(places)
        if !mentions.isEmpty {
            text += "\n\nIts entry is also removed from:\n" + list(mentions.map(\.file))
                + "\n\nPutting the skill back from the Trash won’t restore " + (mentions.count == 1 ? "that entry." : "those entries.")
        }
        if !namesakes.isEmpty { text += "\n\nA different skill with the same name stays:\n" + list(namesakes) }
        guard ask("Delete “\(skill.name)”?", text, button: "Delete") else { return }
        var left = places + mentions.map(\.file)   // in the order they go
        do {
            for place in places {
                // A link's target may already be gone by its turn, so look at the link itself.
                if (try? FileManager.default.attributesOfItem(atPath: place.path)) != nil {
                    try FileManager.default.trashItem(at: place, resultingItemURL: nil)
                }
                left.removeFirst()
            }
            for mention in mentions { try mention.remove(skill.id); left.removeFirst() }
        } catch {
            guard left.count < places.count + mentions.count else {
                return tell("“\(skill.name)” wasn’t deleted", error.localizedDescription)
            }
            tell("“\(skill.name)” was only partly deleted", error.localizedDescription + "\n\nStill to remove it from:\n" + list(left))
        }
        done([skill])
    }

    /// A JSON file that names skills as the keys of one of its objects.
    private struct Mention: Hashable {
        let file: URL
        let section: String

        func has(_ id: String) -> Bool {
            let root = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            return (root?[section] as? [String: Any])?[id] != nil
        }
        func remove(_ id: String) throws {
            let file = file.resolvingSymlinksInPath()   // a settings file is often a link into dotfiles
            guard let text = JSONText.removing(id, from: section, in: try Data(contentsOf: file)) else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "Skelf couldn’t edit \(shortPath(file.path))."])
            }
            try text.write(to: file, options: .atomic)
        }
    }

    /// Every copy of a skill and every link to it, and the files that mention it. A different skill
    /// that only has the same name stays, with its settings.
    private static func traces(of skill: Skill) -> (places: [URL], mentions: [Mention], namesakes: [URL]) {
        let fm = FileManager.default
        var places: [URL] = [], mentions: [Mention] = [], namesakes: [URL] = []
        SkillStore.invalidateRootCache()   // a project added a moment ago counts too
        for root in SkillStore.discoverRoots() {
            var found = false
            for folder in [root.installed, root.enabled].compactMap({ $0 }) {
                let place = folder.appendingPathComponent(skill.id), md = place.appendingPathComponent("SKILL.md")
                guard fm.fileExists(atPath: md.path) else { continue }
                let same = fm.contentsEqual(atPath: md.path, andPath: skill.skillMDPath)
                    || !skill.description.isEmpty && SkillStore.parseFrontmatter(md).description == skill.description
                guard same else { if !namesakes.contains(place) { namesakes.append(place) }; continue }
                found = true
                if !places.contains(where: { $0.path == place.path }) { places.append(place) }
            }
            guard found else { continue }
            mentions += root.lock.map { [Mention(file: $0, section: "skills")] } ?? []
            mentions += (root.project.map(ClaudeSettings.files(ofProject:)) ?? []).map { Mention(file: $0, section: "skillOverrides") }
        }
        if namesakes.isEmpty {
            mentions += SkillStore.configBases().map { Mention(file: $0.appendingPathComponent("settings.json"), section: "skillOverrides") }
        }
        var seen = Set<Mention>()
        return (places, mentions.filter { seen.insert($0).inserted && $0.has(skill.id) }, namesakes)
    }

    // MARK: Plugins

    private static func confirmPlugin(_ skill: Skill, _ gone: [Skill], _ stays: [SkillRemoval], _ uninstall: () -> Void) {
        let plugin = skill.plugin ?? skill.name
        let names = gone.prefix(8).map(\.name).joined(separator: ", ") + (gone.count > 8 ? " and \(gone.count - 8) more" : "")
        let skills = gone.count == 1 ? "its one skill" : "its \(gone.count) skills"
        var text = "“\(skill.name)” is part of this plugin and can’t be deleted on its own. "
        if stays.isEmpty {
            // `claude plugin uninstall` deletes the plugin's data folder along with its last install.
            text += "Uninstalling deletes \(skills), anything else the plugin added, and its saved data."
        } else {
            text += "Uninstalling removes the plugin and \(skills) from \(place(skill.removal)) only."
        }
        if gone.count > 1 { text += "\n\n" + names }
        if !stays.isEmpty {
            text += "\n\nThe plugin stays installed for \(ListFormatter.localizedString(byJoining: stays.map(place))), with its saved data."
        }
        if case .plugin(_, let scope, let project?, _) = skill.removal {
            let file = project.appendingPathComponent(scope == "local" ? ".claude/settings.local.json" : ".claude/settings.json")
            text += "\n\nThe plugin’s entry is also removed from:\n" + list([file])
        }
        text += "\n\nNothing goes to the Trash. To get the plugin back, install it again."
        let copied = gone.filter { !$0.otherCopies.isEmpty }
        if !copied.isEmpty {
            text += "\n\n" + (copied.count == 1 ? "A copy of “\(copied[0].name)” stays" : "Copies of \(copied.count) of these skills stay") + " in:\n"
                + Set(copied.flatMap(\.otherCopies).map { shortPath(($0 as NSString).deletingLastPathComponent) }).sorted().joined(separator: "\n")
        }
        if ask("Uninstall “\(plugin)”?", text, button: "Uninstall") { uninstall() }
    }

    private static func place(_ install: SkillRemoval?) -> String {
        guard case .plugin(_, _, let project?, _) = install else { return "your user account" }
        return shortPath(project.path)
    }

    private static func uninstall(_ id: String, scope: String, project: URL?, base: URL, _ done: @escaping () -> Void) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var env = ProcessInfo.processInfo.environment
        // An app opened from Finder doesn't get the shell's PATH.
        let folders = (env["PATH"] ?? "").split(separator: ":").map(String.init)
            + [home.path + "/.local/bin", home.path + "/.claude/local", "/opt/homebrew/bin", "/usr/local/bin"]
        guard let claude = folders.map({ $0 + "/claude" }).first(where: FileManager.default.isExecutableFile(atPath:)) else {
            let command = (project.map { "cd '\($0.path)' && " } ?? "") + "claude plugin uninstall \(id) --scope \(scope)"
            return tell("The plugin wasn’t uninstalled", "Skelf couldn’t find Claude Code’s claude command. To uninstall the plugin yourself, run this in Terminal:\n\n\(command)")
        }
        env["PATH"] = folders.joined(separator: ":")
        if base.standardizedFileURL != home.appendingPathComponent(".claude").standardizedFileURL { env["CLAUDE_CONFIG_DIR"] = base.path }
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: claude)
        process.arguments = ["plugin", "uninstall", id, "--scope", scope]
        process.environment = env
        process.currentDirectoryURL = project ?? home
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: String?
            do {
                try process.run()
                let text = String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                process.waitUntilExit()
                if process.terminationStatus != 0 { failure = text.trimmingCharacters(in: .whitespacesAndNewlines) }
            } catch { failure = error.localizedDescription }
            DispatchQueue.main.async {
                if let failure { tell("The plugin wasn’t uninstalled", failure) } else { done() }
            }
        }
    }

    // MARK: Dialogs

    private static func ask(_ title: String, _ text: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text.withoutOrphans
        alert.addButton(withTitle: button).hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private static func tell(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text.withoutOrphans
        alert.runModal()
    }

    private static func list(_ files: [URL]) -> String { files.map { shortPath($0.path) }.joined(separator: "\n") }

    private static func shortPath(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }
}

/// Takes one entry out of a JSON file and leaves every other byte as it was: these are files people
/// write and compare by hand, so they can't come back reordered or reindented.
enum JSONText {
    static func removing(_ name: String, from section: String, in data: Data) -> Data? {
        func object(_ data: Data) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] }
        guard var expected = object(data), var entries = expected[section] as? [String: Any] else { return nil }
        entries[name] = nil
        expected[section] = entries

        let bytes = [UInt8](data)
        guard let top = bytes.firstIndex(of: UInt8(ascii: "{")),
              let object = members(bytes, top).last(where: { $0.key == section }) else { return nil }
        let list = members(bytes, object.value)
        guard let i = list.firstIndex(where: { $0.key == name }) else { return nil }
        // Up to the next entry, or back to the one before when it's the last.
        let cut = i + 1 < list.count ? list[i].start..<list[i + 1].start
            : i > 0 ? list[i - 1].end..<list[i].end : (object.value + 1)..<(object.end - 1)
        let out = Data(bytes[..<cut.lowerBound] + bytes[cut.upperBound...])
        // Only hand back text that says exactly the same, minus that entry.
        return Self.same(expected, try? JSONSerialization.jsonObject(with: out)) ? out : nil
    }

    private static func same(_ a: [String: Any], _ b: Any?) -> Bool { (b as? NSDictionary)?.isEqual(to: a) ?? false }

    private struct Member { let key: String; let start, value, end: Int }

    /// The members of the object opening at `open`, in valid JSON.
    private static func members(_ b: [UInt8], _ open: Int) -> [Member] {
        guard b[open] == UInt8(ascii: "{") else { return [] }
        func skipSpace(_ i: Int) -> Int { b[i...].firstIndex { ![0x20, 0x09, 0x0A, 0x0D].contains($0) } ?? b.count }
        var out: [Member] = [], i = skipSpace(open + 1)
        while i < b.count, b[i] == UInt8(ascii: "\"") {
            let keyEnd = skipValue(b, i)
            let key = (try? JSONSerialization.jsonObject(with: Data(b[i..<keyEnd]), options: .fragmentsAllowed)) as? String ?? ""
            let value = skipSpace(skipSpace(keyEnd) + 1), end = skipValue(b, value)   // +1: the colon
            out.append(Member(key: key, start: i, value: value, end: end))
            i = skipSpace(end)
            guard i < b.count, b[i] == UInt8(ascii: ",") else { break }
            i = skipSpace(i + 1)
        }
        return out
    }

    /// The index just past the value starting at `start`.
    private static func skipValue(_ b: [UInt8], _ start: Int) -> Int {
        var i = start, depth = 0, inString = false
        while i < b.count {
            let c = b[i]
            if inString {
                if c == UInt8(ascii: "\\") { i += 1 } else if c == UInt8(ascii: "\"") { inString = false; if depth == 0 { return i + 1 } }
            } else if c == UInt8(ascii: "\"") {
                inString = true
            } else if c == UInt8(ascii: "{") || c == UInt8(ascii: "[") {
                depth += 1
            } else if c == UInt8(ascii: "}") || c == UInt8(ascii: "]") {
                if depth == 0 { return i }   // the end of the object around a bare value
                depth -= 1
                if depth == 0 { return i + 1 }
            } else if depth == 0, [0x2C, 0x20, 0x09, 0x0A, 0x0D].contains(c) {
                return i
            }
            i += 1
        }
        return i
    }
}
