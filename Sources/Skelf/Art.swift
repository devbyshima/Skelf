// GitHub page verification, creator-avatar + public-domain painting fetching and caching, and art theming helpers.

import AppKit
import ImageIO
import SwiftUI
import Observation
import QuartzCore
import CoreServices
import ServiceManagement
import Carbon.HIToolbox

final class GitHubVerifier {
    static let shared = GitHubVerifier()
    private let key = "verifiedPagesV1"
    private var verified: Set<String>
    private var notFound: Set<String> = []
    private var inflight: Set<String> = []

    init() { verified = Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }

    /// true = page exists, false = confirmed missing (404), nil = not checked yet.
    func status(_ urlString: String) -> Bool? {
        if verified.contains(urlString) { return true }
        if notFound.contains(urlString) { return false }
        return nil
    }

    /// HEAD-check the URL; calls back on the main queue once resolved (or immediately if
    /// already known). Connection-level throttling is handled by URLSession's
    /// httpMaximumConnectionsPerHost (default 6). Must be called on the main queue.
    func verify(_ urlString: String, completion: @escaping () -> Void) {
        if status(urlString) != nil || inflight.contains(urlString) { completion(); return }
        start(urlString, completion)
    }

    private func start(_ s: String, _ completion: @escaping () -> Void) {
        guard let url = URL(string: s) else { notFound.insert(s); completion(); return }
        inflight.insert(s)
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.httpMethod = "HEAD"
        URLSession.shared.dataTask(with: req) { [weak self] _, resp, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.inflight.remove(s)
                if let code = (resp as? HTTPURLResponse)?.statusCode {
                    if code == 200 {
                        self.verified.insert(s)
                        UserDefaults.standard.set(Array(self.verified), forKey: self.key)
                    } else if code == 404 || code == 451 {
                        self.notFound.insert(s)
                    }   // rate-limit / 5xx / transient: leave unknown, retry next launch
                }
                completion()
            }
        }.resume()
    }
}

// MARK: - Grid tile

// Fetches + disk-caches a creator's public GitHub avatar (no token needed:
// https://github.com/<user>.png). Memory + on-disk cache keep scrolling cheap.
final class AvatarStore {
    static let shared = AvatarStore()
    private var mem: [String: NSImage] = [:]
    private var failed: Set<String> = []
    private var waiters: [String: [(NSImage?) -> Void]] = [:]      // who waits for a picture that's on its way
    private let dir: URL

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        dir = base.appendingPathComponent("dev.fulltime.skelf/avatars", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func diskURL(_ creator: String) -> URL {
        dir.appendingPathComponent(creator.replacingOccurrences(of: "/", with: "_") + ".png")
    }

    /// Synchronous cache hit (memory, then disk); nil if not fetched yet.
    func cached(_ creator: String) -> NSImage? {
        if let i = mem[creator] { return i }
        if let i = NSImage(contentsOf: diskURL(creator)) { mem[creator] = i; return i }
        return nil
    }

    /// Fetch if needed; calls back on the main queue with the avatar (or nil). Must be called on main.
    func fetch(_ creator: String, completion: @escaping (NSImage?) -> Void) {
        if let i = cached(creator) { completion(i); return }
        if failed.contains(creator) { completion(nil); return }
        if waiters[creator] != nil { waiters[creator]?.append(completion); return }
        guard let url = URL(string: "https://github.com/\(creator).png?size=460") else { completion(nil); return }
        waiters[creator] = [completion]
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let waiting = self.waiters.removeValue(forKey: creator) ?? []
                let image = data.flatMap(NSImage.init(data:))
                if let data, let image {
                    try? data.write(to: self.diskURL(creator))
                    self.mem[creator] = image
                } else { self.failed.insert(creator) }
                waiting.forEach { $0(image) }
            }
        }.resume()
    }
}

// Per-skill card art: a stunning NASA public-domain space image, drawn from a bundled pool
// (`art-map.json` = a list of image URLs) and assigned to each skill by a stable hash with
// linear-probe dedup, so every skill — present or future, for any user — gets its own
// distinct image. Downloads are disk-cached like avatars. With covers off (or on a fetch
// failure) a skill falls back to a GENERATED themed image (gradient + purpose-matched icon).
// Folders keep their creator avatar (AvatarStore); only skill cards use this.
final class ArtStore {
    static let shared = ArtStore()
    private var pool: [String] = []                            // bundled NASA image URLs (art-map.json)
    private var assignment: [String: Int] = [:]                // skill id → pool index (deduped)
    /// Cut to the shape of a card and decoded, ready to go on the screen.
    private let ready: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 200 << 20                       // some ninety cards
        return cache
    }()
    private var failed: Set<String> = []
    private var round = 0                                      // counted up when everything is forgotten
    private var waiters: [String: [(CGImage?) -> Void]] = [:]  // cards awaiting a picture that's on its way
    private let work: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .userInitiated
        return queue
    }()
    // Bump when the art SOURCE changes so stale on-disk caches are wiped once on upgrade.
    private static let cacheVersion = 6
    private static let cacheVersionKey = "artCacheVersion"
    private let dir: URL

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        dir = base.appendingPathComponent("dev.fulltime.skelf/art", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // One-time wipe of art cached under an older source (old paintings → modern/digital art).
        if UserDefaults.standard.integer(forKey: Self.cacheVersionKey) != Self.cacheVersion {
            if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for f in files { try? FileManager.default.removeItem(at: f) }
            }
            UserDefaults.standard.set(Self.cacheVersion, forKey: Self.cacheVersionKey)
        }
        if let u = skelfResourceBundle.url(forResource: "art-map", withExtension: "json"),
           let d = try? Data(contentsOf: u),
           let arr = try? JSONDecoder().decode([String].self, from: d) {
            pool = arr
        }
    }

    /// Assign a distinct pool image to each installed skill (stable hash + linear-probe dedup),
    /// so a library never repeats an image. Call on load and whenever the skill set changes.
    func updateAssignment(_ ids: [String]) {
        guard !pool.isEmpty else { return }
        var used = Set<Int>(); var map: [String: Int] = [:]
        for id in ids.sorted() {
            var slot = Self.stableIndex(id, pool.count), tries = 0
            while used.contains(slot) && tries < pool.count { slot = (slot + 1) % pool.count; tries += 1 }
            used.insert(slot); map[id] = slot
        }
        assignment = map
    }

    private func poolURL(for id: String) -> String? {
        guard !pool.isEmpty else { return nil }
        return pool[assignment[id] ?? Self.stableIndex(id, pool.count)]
    }

    private static func stableIndex(_ s: String, _ n: Int) -> Int {
        var h: UInt64 = 5381; for b in s.utf8 { h = (h &* 33) ^ UInt64(b) }
        return n > 0 ? Int(h % UInt64(n)) : 0
    }

    /// Forget every downloaded image (memory + disk) so the next view re-fetches it.
    func clearCache() {
        round += 1
        ready.removeAllObjects(); failed.removeAll(); waiters.removeAll()
        if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for f in files { try? FileManager.default.removeItem(at: f) }
        }
    }

    /// Forget one skill's image, once the skill is deleted.
    func forget(_ id: String) {
        ready.removeObject(forKey: id as NSString)
        try? FileManager.default.removeItem(at: diskURL(id))
    }

    private func diskURL(_ id: String) -> URL {
        dir.appendingPathComponent(id.replacingOccurrences(of: "/", with: "_") + ".img")
    }

    /// The skill's picture as a card shows it, if it can be drawn this moment. Nothing with space
    /// pictures turned off: then cards use the generated art.
    func picture(_ id: String) -> CGImage? {
        AppSettings.shared.usePaintings ? ready.object(forKey: id as NSString) : nil
    }

    /// Whether the picture has been downloaded, so `fetch` will have it in the blink of an eye.
    func isHere(_ id: String) -> Bool {
        AppSettings.shared.usePaintings && FileManager.default.fileExists(atPath: diskURL(id).path)
    }

    /// The whole picture at its full size, for a page's banner and for looking at it.
    func whole(_ id: String) -> NSImage? {
        AppSettings.shared.usePaintings ? NSImage(contentsOf: diskURL(id)) : nil
    }

    /// Gets the skill's picture ready, downloading it first if need be; calls back on main with the
    /// picture (or nil: the caller keeps the generated themed fallback). Call on main.
    func fetch(_ skill: Skill, completion: @escaping (CGImage?) -> Void) {
        guard AppSettings.shared.usePaintings else { completion(nil); return }   // generated art only
        let id = skill.id
        if let picture = picture(id) { completion(picture); return }
        // Every card waiting for the same picture hears of it: cells are recycled, so the one that
        // asked first is often gone by the time it's there.
        waiters[id, default: []].append(completion)
        guard waiters[id]?.count == 1 else { return }
        if isHere(id) { return prepare(id) }
        guard !failed.contains(id), let url = poolURL(for: id) else { return hand(nil, to: id) }
        let round = round
        download(Self.sizedURLs(url), 0) { [weak self] data in
            guard let self, self.round == round else { return }
            guard let data, (try? data.write(to: self.diskURL(id))) != nil else {
                self.failed.insert(id)
                return self.hand(nil, to: id)
            }
            self.prepare(id)
        }
    }

    private func prepare(_ id: String) {
        let file = diskURL(id), round = round
        work.addOperation { [weak self] in
            let picture = Self.cut(file)
            DispatchQueue.main.async {
                guard let self, self.round == round else { return }
                if let picture {
                    self.ready.setObject(picture, forKey: id as NSString, cost: picture.bytesPerRow * picture.height)
                } else {
                    try? FileManager.default.removeItem(at: file)    // damaged: the next launch gets it again
                    self.failed.insert(id)
                }
                self.hand(picture, to: id)
            }
        }
    }
    private func hand(_ picture: CGImage?, to id: String) {
        waiters.removeValue(forKey: id)?.forEach { $0(picture) }
    }

    /// The middle of a picture in the shape of a card, as many pixels as the largest card has on a
    /// Retina display. Scaling a picture down here, and well, is what keeps its stars from flickering
    /// and its decoding from holding up the window.
    private static func cut(_ file: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = facts[kCGImagePropertyPixelWidth] as? CGFloat, let h = facts[kCGImagePropertyPixelHeight] as? CGFloat, w > 1, h > 1 else { return nil }
        let most = CGSize(width: 680, height: (680 * CardFlowLayout.aspect).rounded())
        let scale = min(1, max(most.width / w, most.height / h))      // never larger than it is
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: (max(w, h) * scale).rounded(.up)
        ]
        guard let whole = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let size = CGSize(width: whole.width, height: whole.height)
        let width = min(most.width, size.width, (size.height / CardFlowLayout.aspect).rounded(.down))
        let card = CGSize(width: width, height: (width * CardFlowLayout.aspect).rounded(.down))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(card.width), height: Int(card.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.interpolationQuality = .high
        let fill = max(card.width / size.width, card.height / size.height)
        let drawn = CGSize(width: size.width * fill, height: size.height * fill)
        context.draw(whole, in: CGRect(x: (card.width - drawn.width) / 2, y: (card.height - drawn.height) / 2, width: drawn.width, height: drawn.height))
        return context.makeImage()
    }

    // The list names each picture at its best size. Should that one be gone, NASA's others follow.
    private static func sizedURLs(_ url: String) -> [String] {
        guard let tilde = url.range(of: "~", options: .backwards) else { return [url] }
        let base = String(url[..<tilde.lowerBound])
        return [url] + ["~large.jpg", "~orig.jpg", "~medium.jpg"].map { base + $0 }.filter { $0 != url }
    }

    private func download(_ urls: [String], _ i: Int, _ done: @escaping (Data?) -> Void) {
        guard i < urls.count, let url = URL(string: urls[i]) else { done(nil); return }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("Skelf/\(skelfShortVersion) (https://github.com/devbyshima/skelf)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            // Skip multi-hundred-MB masters, and whatever isn't a picture.
            let good = (resp as? HTTPURLResponse)?.statusCode == 200 && (data?.count ?? 0) < 12_000_000
                && data.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }.map(CGImageSourceGetCount) ?? 0 > 0
            DispatchQueue.main.async {
                if good { done(data) } else { self?.download(urls, i + 1, done) }
            }
        }.resume()
    }
}

// Pick a purpose-matched icon for a skill's generated fallback art, by scanning its
// name/category/description for evocative keywords.
func artIcon(for skill: Skill) -> Icon {
    let hay = (skill.name + " " + skill.category + " " + skill.description).lowercased()
    let table: [(String, Icon)] = [
        ("animation", .play), ("animate", .play), ("motion", .wind), ("spring", .wind),
        ("sound", .sound), ("audio", .sound), ("voice", .sound),
        ("icon", .grid), ("morph", .layersDashed),
        ("test", .seal), ("tdd", .seal), ("qa", .seal),
        ("bug", .bug), ("diagnos", .stethoscope), ("debug", .bug),
        ("refactor", .wand), ("architecture", .columns), ("scaffold", .layers),
        ("design", .brush), ("interface", .layout), ("ui", .layout),
        ("prototype", .scribble), ("sketch", .scribble),
        ("domain", .box), ("model", .box), ("language", .language),
        ("prd", .document), ("article", .newspaper), ("writing", .pen), ("write", .pen),
        ("issue", .inbox), ("triage", .inboxDown), ("handoff", .swap),
        ("git", .branch), ("merge", .merge), ("commit", .branch),
        ("review", .checklist), ("decision", .signpost), ("map", .map),
        ("teach", .graduation), ("grill", .flame), ("ask", .chat),
        ("interview", .chat), ("docs", .notebook),
        ("obsidian", .layers), ("vault", .lock), ("market", .megaphone),
        ("human", .user), ("caveman", .walk), ("zoom", .search),
        ("pre-commit", .shieldCheck), ("guardrail", .shield),
        ("shoehorn", .package), ("migrate", .external),
        ("principle", .numbers), ("fragment", .puzzle), ("shape", .shapes),
        ("beat", .timer), ("ubiquitous", .language), ("exercise", .dumbbell)
    ]
    for (word, icon) in table where hay.contains(word) { return icon }
    // category-based default, else a generic spark
    switch skill.category.lowercased() {
    case "engineering": return .hammer
    case "productivity": return .bolt
    case "in-progress": return .hourglass
    case "deprecated": return .archive
    default: return .sparkles
    }
}
