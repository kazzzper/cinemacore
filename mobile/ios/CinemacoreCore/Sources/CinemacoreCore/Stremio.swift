import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// T-069: on-device Stremio addon protocol.
///
/// Addon traffic never touches the Cinemacore gateway. The device calls the
/// addon's public HTTP endpoints directly, and a broken addon is skipped so one
/// bad manifest cannot empty the screen.
public struct StremioManifest: Codable, Hashable, Sendable, Identifiable {
    public let id: String?
    public let version: String?
    public let name: String?
    public let resources: [String]
    public let types: [String]
    public let catalogs: [StremioCatalogDef]
    /// Base URL derived from the manifest URL; never sent by the addon.
    public var baseURL: String = ""

    public var displayName: String { (name?.isEmpty == false ? name : id) ?? "Add-on" }
    public var stableID: String { (id?.isEmpty == false ? id : baseURL) ?? "addon" }

    enum CodingKeys: String, CodingKey {
        case id, version, name, resources, types, catalogs
    }

    public init(
        id: String?, version: String? = nil, name: String? = nil,
        resources: [String] = [], types: [String] = [], catalogs: [StremioCatalogDef] = [],
        baseURL: String = ""
    ) {
        self.id = id
        self.version = version
        self.name = name
        self.resources = resources
        self.types = types
        self.catalogs = catalogs
        self.baseURL = baseURL
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try? c.decode(String.self, forKey: .id)
        version = try? c.decode(String.self, forKey: .version)
        name = try? c.decode(String.self, forKey: .name)
        types = (try? c.decode([String].self, forKey: .types)) ?? []
        catalogs = (try? c.decode([StremioCatalogDef].self, forKey: .catalogs)) ?? []
        // Resources are usually strings, but some addons send objects with a
        // `name` field. Accept both so those addons still install.
        if let strings = try? c.decode([String].self, forKey: .resources) {
            resources = strings
        } else if let objects = try? c.decode([ResourceName].self, forKey: .resources) {
            resources = objects.compactMap(\.name)
        } else {
            resources = []
        }
    }

    private struct ResourceName: Decodable { let name: String? }
}

public struct StremioCatalogDef: Codable, Hashable, Sendable, Identifiable {
    public let type: String
    public let id: String
    public let name: String?

    public var stableID: String { "\(type):\(id)" }
    public init(type: String, id: String, name: String? = nil) {
        self.type = type
        self.id = id
        self.name = name
    }
}

public struct StremioMeta: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let type: String?
    public let name: String
    public let poster: String?
    public let releaseInfo: String?
    public let imdbRating: String?

    public init(id: String, type: String? = nil, name: String, poster: String? = nil, releaseInfo: String? = nil, imdbRating: String? = nil) {
        self.id = id
        self.type = type
        self.name = name
        self.poster = poster
        self.releaseInfo = releaseInfo
        self.imdbRating = imdbRating
    }
}

public struct StremioStream: Codable, Hashable, Sendable, Identifiable {
    public let name: String?
    public let title: String?
    public let url: String
    public let label: String

    public var id: String { url }
    public init(name: String? = nil, title: String? = nil, url: String, label: String) {
        self.name = name
        self.title = title
        self.url = url
        self.label = label
    }
}

public enum StremioProtocol {
    /// Default addon list: Cinemeta ships preinstalled, matching the Stremio app.
    public static let defaultAddons = ["https://v3-cinemeta.strem.io"]

    public static func normalizeManifestURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") else { return nil }
        guard var components = URLComponents(string: trimmed), components.host != nil else { return nil }
        var text = trimmed
        while text.hasSuffix("/") { text.removeLast() }
        if text.lowercased().hasSuffix("/manifest.json") {
            components.path = URLComponents(string: text)?.path ?? components.path
            return components.string
        }
        return text + "/manifest.json"
    }

    public static func parseManifest(manifestURL: String, data: Data) -> StremioManifest? {
        guard let canonical = normalizeManifestURL(manifestURL) else { return nil }
        guard var manifest = try? JSONDecoder().decode(StremioManifest.self, from: data) else { return nil }
        guard (manifest.id?.isEmpty == false) || (manifest.name?.isEmpty == false) else { return nil }
        manifest.baseURL = String(canonical.dropLast("/manifest.json".count))
        return manifest
    }

    public static func catalogURL(baseURL: String, type: String, id: String) -> URL? {
        URL(string: "\(baseURL)/catalog/\(percent(type))/\(percent(id)).json")
    }

    public static func streamURL(baseURL: String, type: String, id: String) -> URL? {
        URL(string: "\(baseURL)/stream/\(percent(type))/\(percent(id)).json")
    }

    public static func catalog(data: Data, type: String) -> [StremioMeta] {
        struct Page: Decodable { let metas: [StremioMeta]? }
        let metas = (try? JSONDecoder().decode(Page.self, from: data))?.metas ?? []
        return metas.compactMap { meta in
            guard !meta.id.isEmpty, !meta.name.isEmpty else { return nil }
            if meta.type?.isEmpty == false { return meta }
            return StremioMeta(id: meta.id, type: type, name: meta.name, poster: meta.poster, releaseInfo: meta.releaseInfo, imdbRating: meta.imdbRating)
        }
    }

    public static func streams(data: Data) -> [StremioStream] {
        struct Page: Decodable { let streams: [RawStream]? }
        struct RawStream: Decodable { let name: String?; let title: String?; let url: String? }
        let raw = (try? JSONDecoder().decode(Page.self, from: data))?.streams ?? []
        return raw.compactMap { stream in
            guard let url = stream.url, url.lowercased().hasPrefix("http://") || url.lowercased().hasPrefix("https://") else { return nil }
            return StremioStream(
                name: stream.name,
                title: stream.title,
                url: url,
                label: qualityLabel(title: stream.title, name: stream.name)
            )
        }
    }

    public static func qualityLabel(title: String?, name: String?) -> String {
        let pattern = "(?i)\\b(2160p|4k|1080p|720p|480p|360p)\\b"
        for candidate in [title ?? "", name ?? ""] {
            if let range = candidate.range(of: pattern, options: .regularExpression) {
                return candidate[range].uppercased()
            }
        }
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Stream" : trimmed
    }

    private static func percent(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? text
    }
}

/// Plain URLSession client for one addon. Callers fetch each addon separately
/// so an error is skipped at the addon boundary.
public struct StremioClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetchManifest(url: String) async -> StremioManifest? {
        guard let canonical = StremioProtocol.normalizeManifestURL(url), let requestURL = URL(string: canonical) else { return nil }
        guard let data = await get(requestURL) else { return nil }
        return StremioProtocol.parseManifest(manifestURL: canonical, data: data)
    }

    public func catalog(manifest: StremioManifest, type: String, id: String) async -> [StremioMeta]? {
        guard let url = StremioProtocol.catalogURL(baseURL: manifest.baseURL, type: type, id: id),
              let data = await get(url) else { return nil }
        return StremioProtocol.catalog(data: data, type: type)
    }

    public func streams(manifest: StremioManifest, type: String, id: String) async -> [StremioStream]? {
        guard let url = StremioProtocol.streamURL(baseURL: manifest.baseURL, type: type, id: id),
              let data = await get(url) else { return nil }
        return StremioProtocol.streams(data: data)
    }

    private func get(_ url: URL) async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request) else { return nil }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        return data
    }
}
