import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// On-device Thenkiri resource detector: searches WordPress posts and extracts
/// DownloadWella gate page URLs. Matches the Go detector's contract so direct
/// mode (without a gateway running `CINEMACORE_RESOURCES=thenkiri`) works out
/// of the box.
public actor ThenkiriDetector {
    public static let providerID = "thenkiri"
    private static let defaultBase = "https://thenkiri.com"
    private static let userAgent = "Mozilla/5.0"
    private static let maxPosts = 10
    private static let maxResults = 20
    private static let pageLimit = 300_000
    private static let cacheTTL: TimeInterval = 10 * 60
    private static let cacheMax = 64

    private struct WPPost: Decodable {
        struct Title: Decodable {
            let rendered: String
        }
        let id: Int
        let link: String
        let title: Title
    }

    private struct CacheEntry {
        let items: [ResourceDetector]
        let expires: Date
    }

    private let session: URLSession
    private let base: String
    private var cache: [String: CacheEntry] = [:]

    public init(session: URLSession = .shared, base: String = "https://thenkiri.com") {
        self.session = session
        self.base = base.hasSuffix("/") ? String(base.dropLast()) : base
    }

    public func find(
        title: String,
        year: Int? = nil,
        season: Int? = nil,
        episode: Int? = nil
    ) async throws(CinemacoreError) -> [ResourceDetector] {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let yearVal = year ?? 0
        let seasonVal = season ?? 0
        let episodeVal = episode ?? 0
        let key = "\(Self.normalize(trimmed))|\(yearVal)|\(seasonVal)|\(episodeVal)"
        if let cached = cache[key], Date() < cached.expires {
            return cached.items
        }
        cache.removeValue(forKey: key)

        let posts: [WPPost]
        if seasonVal > 0 {
            let seasonPosts = try await search(title: "\(trimmed) Season \(seasonVal)")
            posts = seasonPosts.isEmpty ? try await search(title: trimmed) : seasonPosts
        } else {
            posts = try await search(title: trimmed)
        }
        var out: [ResourceDetector] = []
        var seen = Set<String>()
        var postChecked = 0
        var postFailures = 0
        var firstError: CinemacoreError?

        for post in posts {
            if out.count >= Self.maxResults { break }
            let (name, postYear) = Self.splitPostTitle(post.title.rendered)
            guard Self.titleMatches(postName: name, reqTitle: trimmed) else { continue }
            if seasonVal == 0 && episodeVal == 0 && yearVal > 0 && postYear > 0 && yearVal != postYear { continue }
            guard let postURL = URL(string: post.link) else { continue }

            postChecked += 1
            let page: String
            do {
                page = try await fetchText(url: postURL)
            } catch {
                postFailures += 1
                if firstError == nil { firstError = error }
                continue
            }

            for gate in Self.gateLinks(in: page) {
                if out.count >= Self.maxResults { break }
                guard let item = Self.toResource(
                    gate: gate,
                    reqSeason: seasonVal,
                    reqEpisode: episodeVal
                ) else { continue }
                if seen.insert(item.resourceId).inserted {
                    out.append(item)
                }
            }
        }

        if out.isEmpty && postFailures > 0 {
            if postFailures == postChecked, let firstError {
                throw firstError
            }
            // Partial failure: return empty without poisoning the cache.
            return []
        }

        store(key: key, items: out)
        return out
    }

    private func search(title: String) async throws(CinemacoreError) -> [WPPost] {
        guard var components = URLComponents(string: base + "/wp-json/wp/v2/posts") else {
            throw .badURL("Invalid resource search URL.")
        }
        components.queryItems = [
            URLQueryItem(name: "search", value: title),
            URLQueryItem(name: "per_page", value: String(Self.maxPosts)),
            URLQueryItem(name: "_fields", value: "id,link,title,date"),
        ]
        guard let url = components.url else {
            throw .badURL("Invalid resource search URL.")
        }
        let raw = try await fetchText(url: url)
        do {
            return try JSONDecoder().decode([WPPost].self, from: Data(raw.utf8))
        } catch {
            throw .decoding("Could not read download search results.")
        }
    }

    private func fetchText(url: URL) async throws(CinemacoreError) -> String {
        for attempt in 0...1 {
            var request = URLRequest(url: url, timeoutInterval: 8)
            request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await session.data(for: request)
            } catch let error as URLError {
                switch error.code {
                case .cancelled:
                    throw .cancelled
                case .timedOut:
                    throw .timedOut
                case .notConnectedToInternet, .networkConnectionLost:
                    throw .offline
                default:
                    throw .upstream("Could not reach the download source.")
                }
            } catch {
                throw .upstream("Could not reach the download source.")
            }
            guard let http = response as? HTTPURLResponse else {
                throw .upstream("Unexpected response from download source.")
            }
            if (http.statusCode == 429 || http.statusCode == 403) && attempt == 0 {
                try? await Task.sleep(for: .seconds(1))
                continue
            }
            guard (200..<300).contains(http.statusCode) else {
                throw .http(status: http.statusCode, code: nil, message: "Download source returned \(http.statusCode).")
            }
            let capped = data.prefix(Self.pageLimit)
            return String(decoding: capped, as: UTF8.self)
        }
        throw .upstream("Download source refused the request.")
    }

    private func store(key: String, items: [ResourceDetector]) {
        if cache.count >= Self.cacheMax, let first = cache.keys.first {
            cache.removeValue(forKey: first)
        }
        cache[key] = CacheEntry(items: items, expires: Date().addingTimeInterval(Self.cacheTTL))
    }

    // MARK: - Parsing helpers

    static func splitPostTitle(_ rendered: String) -> (String, Int) {
        var text = unescape(rendered)
        if let pipe = text.firstIndex(of: "|") {
            text = String(text[..<pipe])
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var year = 0
        if let match = firstMatch(#"\((\d{4})\)"#, in: text),
           match.numberOfRanges > 1,
           let range = Range(match.range(at: 1), in: text),
           let parsed = Int(text[range]) {
            year = parsed
            text = replacing(#"\(\d{4}\)"#, in: text, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return (text, year)
    }

    static func titleMatches(postName: String, reqTitle: String) -> Bool {
        let p = normalize(postName)
        let q = normalize(reqTitle)
        if p.isEmpty || q.isEmpty || p == q {
            return true
        }
        let noise = #"(?i)\b(?:season\s+\d+(?:\s*[-–]\s*\d+)?|s\d{1,2}(?:\s*e\d{1,3})?|episode\s+\d+|ep\s*\d+|complete(?:\s+series|\s+season)?|full\s+movie|series|movie|hindi\s+dubbed|dual\s+audio|web\s*-?rip|web\s*-?dl|blu\s*-?ray|hdrip|hdcam)\b.*$"#
        let pClean = replacing(noise, in: p, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        let qClean = replacing(noise, in: q, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        return pClean == qClean
    }

    static func normalize(_ value: String) -> String {
        let lowered = value.lowercased()
        let cleaned = replacing(#"[^a-z0-9 ]+"#, in: lowered, with: " ")
        return replacing(#"\s+"#, in: cleaned, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func gateLinks(in page: String) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for match in allMatches(#"<a\b[^>]*\bhref\s*=\s*"([^"]+)""#, in: page) {
            guard match.numberOfRanges > 1,
                  let range = Range(match.range(at: 1), in: page) else { continue }
            let raw = unescape(String(page[range])).trimmingCharacters(in: .whitespacesAndNewlines)
            guard var components = URLComponents(string: raw),
                  let host = components.host?.lowercased(),
                  host == "downloadwella.com" || host.hasSuffix(".downloadwella.com"),
                  components.path.lowercased().hasSuffix(".html") else { continue }
            components.query = nil
            components.fragment = nil
            guard let clean = components.url?.absoluteString else { continue }
            if seen.insert(clean).inserted {
                out.append(clean)
            }
        }
        return out
    }

    private static func toResource(gate: String, reqSeason: Int, reqEpisode: Int) -> ResourceDetector? {
        guard let url = URL(string: gate) else { return nil }
        let path = url.path
        guard let slash = path.lastIndex(of: "/") else { return nil }
        var file = String(path[path.index(after: slash)...])
        if file.lowercased().hasSuffix(".html") {
            file = String(file.dropLast(5))
        }
        guard !file.isEmpty else { return nil }
        let (season, episode, hasEp) = parseEpisode(file)
        if reqSeason > 0 && (!hasEp || season != reqSeason) { return nil }
        if reqEpisode > 0 && (!hasEp || episode != reqEpisode) { return nil }
        var quality: String?
        if let match = firstMatch(#"(?i)\b(2160p|1080p|720p|480p|360p)\b"#, in: file),
           match.numberOfRanges > 1,
           let range = Range(match.range(at: 1), in: file) {
            quality = String(file[range]).lowercased()
        }
        let trimmedPath = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return ResourceDetector(
            resourceId: "\(providerID):\(trimmedPath)",
            name: file,
            provider: providerID,
            kind: "download",
            url: gate,
            quality: quality,
            size: nil,
            season: hasEp ? season : nil,
            episode: hasEp ? episode : nil
        )
    }

    static func parseEpisode(_ file: String) -> (Int, Int, Bool) {
        guard let match = firstMatch(#"(?i)(?:^|[^a-z0-9])s(\d{1,2})[ ._-]?e(\d{1,3})(?:[^0-9]|$)"#, in: file),
              match.numberOfRanges > 2,
              let sRange = Range(match.range(at: 1), in: file),
              let eRange = Range(match.range(at: 2), in: file),
              let s = Int(file[sRange]),
              let e = Int(file[eRange]) else {
            return (0, 0, false)
        }
        return (s, e, true)
    }

    private static func firstMatch(_ pattern: String, in text: String) -> NSTextCheckingResult? {
        allMatches(pattern, in: text).first
    }

    private static func allMatches(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(
            pattern: pattern,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    private static func replacing(_ pattern: String, in text: String, with replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return text
        }
        return regex.stringByReplacingMatches(
            in: text,
            range: NSRange(text.startIndex..., in: text),
            withTemplate: replacement
        )
    }

    private static func unescape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#038;", with: "&")
            .replacingOccurrences(of: "&#8211;", with: "-")
            .replacingOccurrences(of: "&#8217;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}
