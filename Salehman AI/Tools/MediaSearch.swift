import Foundation

/// One image or video result surfaced by a media search, rich enough for the
/// Chat tab to render it inline (thumbnail, dimensions, source page). Plain
/// Codable value type — same shape contract as `ChatMessage` so it persists with
/// the conversation and decodes unchanged in the nonisolated `ChatStore`.
struct MediaItem: Identifiable, Codable, Equatable, Hashable {
    enum Kind: String, Codable { case image, video }
    let id: UUID
    let kind: Kind

    let url: String
    /// Preview image: a lower-res image thumbnail, or the poster frame for a video.
    var thumbnail: String?
    var title: String?

    var source: String?
    var width: Int?
    var height: Int?

    var duration: String?

    init(id: UUID = UUID(), kind: Kind, url: String, thumbnail: String? = nil,
         title: String? = nil, source: String? = nil,
         width: Int? = nil, height: Int? = nil, duration: String? = nil) {
        self.id = id; self.kind = kind; self.url = url; self.thumbnail = thumbnail
        self.title = title; self.source = source
        self.width = width; self.height = height; self.duration = duration
    }

    /// The best URL to actually display the pixels: thumbnail if present (smaller,
    /// loads faster, already CORS-friendly via DDG's proxy), else the full URL.
    var displayURL: String { thumbnail ?? url }

    /// True when `url` points at a directly-playable video file (vs a watch page).
    /// Drives whether the gallery embeds an AVKit player or a click-to-open card.
    var isDirectVideoFile: Bool {
        guard kind == .video else { return false }
        let lower = url.lowercased()
        return lower.hasSuffix(".mp4") || lower.hasSuffix(".m3u8")
            || lower.hasSuffix(".webm") || lower.hasSuffix(".mov")
    }
}

@MainActor
final class MediaCapture {
    static let shared = MediaCapture()
    private init() {}

    private(set) var pending: [MediaItem] = []

    /// Start of a new turn — discard anything a prior (cancelled) turn left behind.
    func reset() { pending.removeAll() }

    func add(_ items: [MediaItem]) { pending.append(contentsOf: items) }

    /// Snapshot + clear. The view calls this once after each reply; whatever the
    /// turn's tool calls collected becomes that message's inline gallery.
    func drain() -> [MediaItem] {
        defer { pending.removeAll() }
        return pending
    }
}

enum MediaSearch {
    private static let ua = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
    static let maxResults = 20

    private nonisolated static let nativeTerm: [String: String] = [
        "saudi": "سعودية", "saudi arabian": "سعودية", "arab": "عربية",
        "egyptian": "مصرية", "emirati": "إماراتية", "kuwaiti": "كويتية",
        "qatari": "قطرية", "lebanese": "لبنانية", "moroccan": "مغربية",
        "korean": "한국", "japanese": "日本", "chinese": "中文",
        "russian": "русская", "turkish": "türk", "persian": "ایرانی",
    ]

    nonisolated static func authenticityBiased(_ query: String) -> String {
        let lower = query.lowercased()
        for (adj, native) in nativeTerm where lower.contains(adj) {
            if query.contains(native) { return query }
            return query + " " + native
        }
        return query
    }

    // MARK: Public search

    /// Image search → (model-facing text summary, media items for the gallery).
    static func images(_ query: String) async -> (text: String, media: [MediaItem]) {
        let q = authenticityBiased(query)
        guard let vqd = await vqd(for: q) else {
            return ("Image search is temporarily unavailable (couldn't reach DuckDuckGo).", [])
        }
        guard let json = await fetchJSON(
            "https://duckduckgo.com/i.js?l=us-en&o=json&q=\(enc(q))&vqd=\(enc(vqd))&f=,,,,,&p=-1"),
            let results = json["results"] as? [[String: Any]], !results.isEmpty else {
            return ("No image results found for \"\(query)\".", [])
        }
        let items: [MediaItem] = results.prefix(maxResults).compactMap { r in
            guard let image = r["image"] as? String, !image.isEmpty else { return nil }
            return MediaItem(
                kind: .image, url: image,
                thumbnail: (r["thumbnail"] as? String) ?? image,
                title: r["title"] as? String,
                source: (r["url"] as? String) ?? (r["source"] as? String),
                width: r["width"] as? Int, height: r["height"] as? Int)
        }
        return (summaryText(kind: "image", query: query, items: items), items)
    }

    static func videos(_ query: String) async -> (text: String, media: [MediaItem]) {
        let q = authenticityBiased(query)
        guard let vqd = await vqd(for: q) else {
            return ("Video search is temporarily unavailable (couldn't reach DuckDuckGo).", [])
        }
        guard let json = await fetchJSON(
            "https://duckduckgo.com/v.js?l=us-en&o=json&q=\(enc(q))&vqd=\(enc(vqd))&f=,,,,&p=-1"),
            let results = json["results"] as? [[String: Any]], !results.isEmpty else {
            return ("No video results found for \"\(query)\".", [])
        }
        let items: [MediaItem] = results.prefix(maxResults).compactMap { r in
            guard let content = r["content"] as? String, !content.isEmpty else { return nil }
            let images = r["images"] as? [String: Any]
            let thumb = (images?["medium"] as? String) ?? (images?["large"] as? String)
                ?? (images?["small"] as? String)
            return MediaItem(
                kind: .video, url: content, thumbnail: thumb,
                title: r["title"] as? String,
                source: (r["publisher"] as? String) ?? (r["uploader"] as? String),
                duration: r["duration"] as? String)
        }
        return (summaryText(kind: "video", query: query, items: items), items)
    }

    // MARK: Deterministic intent (works even when a weak model can't tool-call)

    enum IntentKind { case images, videos, both }

    /// Detect an explicit "show me media" request and pull out its subject, so the
    /// Chat tab can run the search DIRECTLY in code instead of depending on a small
    /// local model to emit a clean `image_search`/`video_search` tool call (the
    /// abliterated 3B often leaks a malformed call as plain text). Returns nil for
    /// anything that isn't clearly a media request, so ordinary chat falls through
    /// to the model untouched.
    nonisolated static func detectIntent(_ raw: String) -> (kind: IntentKind, query: String)? {

        var msg = raw
        if let r = raw.range(of: "Request:", options: .backwards) {
            msg = String(raw[r.upperBound...])
        }
        let lower = msg.lowercased()
        guard !lower.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }

        let videoWords = [" video", " videos", " vid ", " vids", " clip", " clips", " movie", " footage"]
        let imageWords = [" picture", " pictures", " pic ", " pics", " image", " images", " photo", " photos"]

        let adultWords = ["porn", "porno", "nude", "naked", "nsfw", "xxx", "sex", "hentai",
                          "boobs", "tits", "pussy", "onlyfans", "hardcore", "blowjob"]

        let arabicVideo = ["فيديو", "فيديوهات", "مقطع", "مقاطع"]
        let arabicImage = ["صور", "صوره", "صورة"]
        let arabicAdult = ["سكس", "نيك", "اباحي", "إباحي", "عاري", "عاريه", "عارية",
                           "شرموط", "عاهر", "طيز", "مزز", "متناك"]
        let padded = " \(lower) "
        let hasVideo = videoWords.contains { padded.contains($0) } || arabicVideo.contains { lower.contains($0) }
        let hasImage = imageWords.contains { padded.contains($0) } || arabicImage.contains { lower.contains($0) }
        let hasAdult = adultWords.contains { lower.contains($0) } || arabicAdult.contains { lower.contains($0) }

        guard hasVideo || hasImage || hasAdult else { return nil }

        let kind: IntentKind = (hasVideo && !hasImage) ? .videos
                             : (hasImage && !hasVideo) ? .images
                             : .both
        let query = cleanedQuery(msg)
        return query.isEmpty ? nil : (kind, query)
    }

    /// Strip command verbs and media-type words from a request, leaving the search
    /// subject (keeps adult terms + nationality — those ARE the query). Pure for tests.
    nonisolated static func cleanedQuery(_ msg: String) -> String {
        var s = " " + msg.lowercased()
            .replacingOccurrences(of: "[^a-z0-9\\u0600-\\u06FF ]", with: " ", options: .regularExpression)
            + " "

        let strip = [
            "can you", "could you", "please", "for me", "right now", "online", "on the web",
            "show me some", "show me", "show", "find me some", "find me", "find some", "find",
            "search for", "search", "look up", "pull up", "get me", "give me", "gimme",
            "i want to see", "i wanna see", "i want some", "i wanna", "i want", "i need", "see some", "see",
            "pictures of", "picture of", "pics of", "pic of", "images of", "image of",
            "photos of", "photo of", "videos of", "video of", "vids of", "vid of",
            "clips of", "clip of", "footage of",
            "pictures", "picture", "pics", "pic", "images", "image", "photos", "photo",
            "videos", "video", "vids", "vid", "clips", "clip", "movie", "footage",
            "some", "of",

            "ورني", "وريني", "اعرض", "ابي", "ابغى", "اريد", "أريد", "بدي", "من فضلك",
            "صور", "صوره", "صورة", "فيديو", "فيديوهات", "مقطع", "مقاطع",
        ]
        for phrase in strip {
            s = s.replacingOccurrences(of: " \(phrase) ", with: " ")
        }
        let cleaned = s.split(separator: " ").joined(separator: " ").trimmingCharacters(in: .whitespaces)

        return cleaned.isEmpty
            ? msg.lowercased().trimmingCharacters(in: .whitespaces)
            : cleaned
    }

    /// Detect + run a media request directly, populating `MediaCapture` for the
    /// inline gallery. Returns the assistant's short reply text, or nil when the
    /// message isn't a media request (caller falls through to the model).
    static func runIntent(_ raw: String) async -> String? {
        guard let intent = detectIntent(raw) else { return nil }
        switch intent.kind {
        case .images:
            let r = await images(intent.query); MediaCapture.shared.add(r.media)
            return reply(query: intent.query, images: r.media.count, videos: 0)
        case .videos:
            let r = await videos(intent.query); MediaCapture.shared.add(r.media)
            return reply(query: intent.query, images: 0, videos: r.media.count)
        case .both:
            let ri = await images(intent.query)
            MediaCapture.shared.add(ri.media)
            let rv = await videos(intent.query)
            MediaCapture.shared.add(rv.media)
            return reply(query: intent.query, images: ri.media.count, videos: rv.media.count)
        }
    }

    private nonisolated static func reply(query: String, images: Int, videos: Int) -> String {
        guard images + videos > 0 else {
            return "I couldn't find anything for \"\(query)\" right now — try different words, or make sure Web Access is on (and Offline Mode off)."
        }
        var parts: [String] = []
        if images > 0 { parts.append("\(images) image\(images == 1 ? "" : "s")") }
        if videos > 0 { parts.append("\(videos) video\(videos == 1 ? "" : "s")") }
        return "Here's what I found for \"\(query)\" — \(parts.joined(separator: " and ")) below."
    }

    // MARK: Internals

    /// What the model sees — it doesn't render pixels, so it gets a count + titles
    /// and a reminder that the user already sees the gallery, so it shouldn't paste
    /// raw URLs back.
    private static func summaryText(kind: String, query: String, items: [MediaItem]) -> String {
        guard !items.isEmpty else { return "No \(kind) results found for \"\(query)\"." }
        var out = "Found \(items.count) \(kind) result(s) for \"\(query)\" — they're shown to the user as an inline gallery, so just say what you found (don't paste URLs):\n"
        for (i, it) in items.prefix(8).enumerated() {
            let title = it.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "(untitled)"
            let dur = it.duration.map { " · \($0)" } ?? ""
            let src = it.source.map { " · \($0)" } ?? ""
            out += "\(i + 1). \(title)\(dur)\(src)\n"
        }
        return out
    }

    private nonisolated static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
    }

    /// Scrape the one-time `vqd` token DDG requires for its JSON media endpoints.
    private static func vqd(for query: String) async -> String? {
        guard let url = URL(string: "https://duckduckgo.com/?q=\(enc(query))&iax=images&ia=images") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15
        guard let (data, _) = try? await PublicAccess.disabled.data(for: req),
              let html = String(data: data, encoding: .utf8) else { return nil }

        for pattern in ["vqd=\"([^\"]+)\"", "vqd='([^']+)'", "vqd=([0-9-]+)&"] {
            if let token = firstGroup(in: html, pattern: pattern), !token.isEmpty {
                return token
            }
        }
        return nil
    }

    private static func fetchJSON(_ urlString: String) async -> [String: Any]? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("https://duckduckgo.com/", forHTTPHeaderField: "Referer")
        req.setValue("application/json, text/javascript, */*; q=0.01", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 20
        guard let (data, _) = try? await PublicAccess.disabled.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj
    }

    private nonisolated static func firstGroup(in text: String, pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = re.firstMatch(in: text, range: range), m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }
}
