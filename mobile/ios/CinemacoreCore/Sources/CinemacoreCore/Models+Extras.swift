import Foundation

/// One provider caption from a free-text search (T-063). Picking it downloads
/// through the existing caption path, so timing controls apply unchanged.
public struct CaptionHit: Identifiable, Hashable, Sendable, Codable {
    public let title: String?
    public let lang: String
    public let name: String?
    public let url: String
    public let format: String?
    public let release: String?

    public var id: String { url }

    public init(title: String? = nil, lang: String, name: String? = nil, url: String, format: String? = nil, release: String? = nil) {
        self.title = title
        self.lang = lang
        self.name = name
        self.url = url
        self.format = format
        self.release = release
    }

    public var displayName: String {
        [name, title, release].compactMap { value in
            guard let value, !value.isEmpty else { return nil }
            return value
        }.joined(separator: " · ")
    }

    public var subtitleTrack: SubtitleTrack {
        SubtitleTrack(
            language: name ?? lang,
            url: url,
            format: format ?? "vtt",
            source: release ?? title,
            provider: .provider
        )
    }
}

/// One chip group from the provider's filter schema (T-067).
public struct FilterGroup: Identifiable, Hashable, Sendable, Codable {
    public let key: String
    public let title: String
    public let values: [String]

    public var id: String { key }

    public init(key: String, title: String, values: [String]) {
        self.key = key
        self.title = title
        self.values = values
    }
}

/// The genre/year pair a browse request narrows by.
public struct FilterSelection: Hashable, Sendable {
    public var genre: String
    public var year: String

    public init(genre: String = "", year: String = "") {
        self.genre = genre
        self.year = year
    }
}

/// One cast member with the titles in the loaded catalogue that credit them.
public struct Person: Hashable, Sendable, Codable {
    public let name: String
    public let role: String?
    public let avatar: String?
    public let titles: [Subject]

    public init(name: String, role: String? = nil, avatar: String? = nil, titles: [Subject] = []) {
        self.name = name
        self.role = role
        self.avatar = avatar
        self.titles = titles
    }
}

// MARK: - Live TV add-on

public struct LiveCountry: Identifiable, Hashable, Sendable, Codable {
    public let code: String
    public let name: String
    public let flag: String?

    public var id: String { code }

    public init(code: String, name: String, flag: String? = nil) {
        self.code = code
        self.name = name
        self.flag = flag
    }
}

public struct LiveStream: Hashable, Sendable, Codable {
    public let url: String
    public let type: String?
    public let name: String?

    public init(url: String, type: String? = nil, name: String? = nil) {
        self.url = url
        self.type = type
        self.name = name
    }
}

public struct LiveChannel: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public let title: String
    public let country: String?
    public let logo: String?
    public let streams: [LiveStream]

    public init(id: String, title: String, country: String? = nil, logo: String? = nil, streams: [LiveStream] = []) {
        self.id = id
        self.title = title
        self.country = country
        self.logo = logo
        self.streams = streams
    }

    /// The first HLS URL and the alternates. Only these play in the existing
    /// player, with no MovieBox headers on the third-party CDN hosts.
    public var hlsURL: URL? {
        streams.first { ($0.type?.lowercased() == "hls") || $0.url.lowercased().contains(".m3u8") }
            .flatMap { URL(string: $0.url) }
    }
}

public struct LiveChannelPage: Hashable, Sendable, Codable {
    public let items: [LiveChannel]
    public let page: Int
    public let hasMore: Bool
    public let total: Int?

    public init(items: [LiveChannel], page: Int, hasMore: Bool, total: Int? = nil) {
        self.items = items
        self.page = page
        self.hasMore = hasMore
        self.total = total
    }

    /// An empty page is the designed "Not available in this region" state.
    public var isEmptyRegion: Bool { items.isEmpty && !hasMore }
}
