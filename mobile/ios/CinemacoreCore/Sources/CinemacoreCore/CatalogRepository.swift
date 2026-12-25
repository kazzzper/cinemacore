import Foundation

/// The catalog boundary every screen talks to.
///
/// The app never talks to a provider directly. Every source implements this
/// boundary, and tests replace it with their own stub.
public protocol CatalogRepository: Sendable {
    /// Landing rails.
    func home() async throws(CinemacoreError) -> Page
    /// Free-text search.
    func search(_ query: String) async throws(CinemacoreError) -> [Subject]
    /// One title, without its episode tree.
    func detail(id: String) async throws(CinemacoreError) -> Subject
    /// The season/episode tree for a series.
    func seasons(subjectID: String) async throws(CinemacoreError) -> [Season]
    /// Resolved playback sources for one episode (or a movie when both are nil).
    func playInfo(subjectID: String, season: Int?, episode: Int?) async throws(CinemacoreError) -> PlayInfo
    /// Type-ahead terms.
    func suggestions(for query: String) async throws(CinemacoreError) -> [String]
    /// Titles the source groups with one. An empty list is a real answer and
    /// hides the rail; it is never an error the page has to render.
    func related(subjectID: String) async throws(CinemacoreError) -> [Subject]
    /// One page of the source's ranked list. An empty category asks for the
    /// source's default one.
    func rankings(category: String, page: Int) async throws(CinemacoreError) -> Ranking
    /// Words the source is currently trending. An empty list hides the block.
    func hotSearches() async throws(CinemacoreError) -> [String]
    /// Curated discovery list. An empty list hides the home rail.
    func discovery() async throws(CinemacoreError) -> [Subject]
    /// Search provider captions by free text. Empty hides the picker field.
    func searchSubtitles(query: String) async throws(CinemacoreError) -> [CaptionHit]
    /// The provider's filter chip schema.
    func filters(subjectType: Int) async throws(CinemacoreError) -> [FilterGroup]
    /// Narrow the loaded catalogue by a genre/year pair.
    func browse(selection: FilterSelection) async throws(CinemacoreError) -> [Subject]
    /// One cast member with their credited titles.
    func person(name: String) async throws(CinemacoreError) -> Person
    /// T-070 Live TV add-on routes; empty when the add-on flag is off.
    func liveCountries() async throws(CinemacoreError) -> [LiveCountry]
    func liveChannels(country: String, page: Int) async throws(CinemacoreError) -> LiveChannelPage
    /// T-068: one row per streaming service the catalogue exposes; empty rows hidden.
    func ott() async throws(CinemacoreError) -> [Section]
    /// Opt-in resource detectors: download gate pages for a title. Empty hides
    /// the downloads block; the URL is resolved on the device at download time.
    var supportsResourceDetectors: Bool { get }
    func resourceDetectors(
        title: String,
        year: Int?,
        season: Int?,
        episode: Int?
    ) async throws(CinemacoreError) -> [ResourceDetector]

    /// Where the data came from, shown in Settings.
    var sourceName: String { get }
}

extension CatalogRepository {
    /// Sources that do not model relations answer with nothing, so no screen
    /// has to special-case a feature the source lacks.
    public func related(subjectID: String) async throws(CinemacoreError) -> [Subject] { [] }

    public func rankings(category: String, page: Int) async throws(CinemacoreError) -> Ranking {
        Ranking(category: category)
    }

    public func hotSearches() async throws(CinemacoreError) -> [String] { [] }

    public func discovery() async throws(CinemacoreError) -> [Subject] { [] }

    public func searchSubtitles(query: String) async throws(CinemacoreError) -> [CaptionHit] { [] }

    public func filters(subjectType: Int) async throws(CinemacoreError) -> [FilterGroup] { [] }

    public func browse(selection: FilterSelection) async throws(CinemacoreError) -> [Subject] {
        let page = try await home()
        var seen = Set<String>()
        return page.sections.flatMap(\.items).filter { subject in
            guard !subject.id.isEmpty, seen.insert(subject.id).inserted else { return false }
            return FilterMatcher.matches(subject, selection: selection)
        }.sorted { $0.title < $1.title }
    }

    public func person(name: String) async throws(CinemacoreError) -> Person {
        Person(name: name)
    }

    public func liveCountries() async throws(CinemacoreError) -> [LiveCountry] { [] }

    public func liveChannels(country: String, page: Int) async throws(CinemacoreError) -> LiveChannelPage {
        LiveChannelPage(items: [], page: page, hasMore: false)
    }

    public func ott() async throws(CinemacoreError) -> [Section] { [] }

    public var supportsResourceDetectors: Bool { false }

    public func resourceDetectors(
        title: String,
        year: Int?,
        season: Int?,
        episode: Int?
    ) async throws(CinemacoreError) -> [ResourceDetector] { [] }
}

/// A catalogue that cannot answer because the source is unreachable.
///
/// Used when no network route exists or the chosen source did not respond.
/// Every read fails with the same error, so every screen shows the offline
/// state and a way to reach Downloads instead of sample data.
public struct UnavailableCatalogRepository: CatalogRepository {
    public let error: CinemacoreError

    public init(error: CinemacoreError = .offline) {
        self.error = error
    }

    public var sourceName: String { "Unavailable" }

    public func home() async throws(CinemacoreError) -> Page { throw error }
    public func search(_ query: String) async throws(CinemacoreError) -> [Subject] { throw error }
    public func detail(id: String) async throws(CinemacoreError) -> Subject { throw error }
    public func seasons(subjectID: String) async throws(CinemacoreError) -> [Season] { throw error }
    public func playInfo(
        subjectID: String,
        season: Int?,
        episode: Int?
    ) async throws(CinemacoreError) -> PlayInfo { throw error }
    public func suggestions(for query: String) async throws(CinemacoreError) -> [String] { throw error }
}

/// Reads the Cinemacore contract over HTTP.
public struct RemoteCatalogRepository: CatalogRepository {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public init(baseURL: URL) {
        self.client = APIClient(baseURL: baseURL)
    }

    public var sourceName: String { client.baseURL.host() ?? client.baseURL.absoluteString }

    public func home() async throws(CinemacoreError) -> Page {
        try await client.send(APIRequest(path: "/v1/home"))
    }

    public func search(_ query: String) async throws(CinemacoreError) -> [Subject] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let response: SearchResponse = try await client.send(
            APIRequest(path: "/v1/search", query: ["q": trimmed])
        )
        return response.items
    }

    public func detail(id: String) async throws(CinemacoreError) -> Subject {
        try await client.send(APIRequest(path: "/v1/detail/\(id)"))
    }

    public func seasons(subjectID: String) async throws(CinemacoreError) -> [Season] {
        let response: SeasonsResponse = try await client.send(
            APIRequest(path: "/v1/detail/\(subjectID)/seasons")
        )
        return response.seasons
    }

    public func related(subjectID: String) async throws(CinemacoreError) -> [Subject] {
        let response: RelatedResponse = try await client.send(
            APIRequest(path: "/v1/detail/\(subjectID)/related")
        )
        return response.items
    }

    public func rankings(category: String, page: Int) async throws(CinemacoreError) -> Ranking {
        var query = ["page": String(page)]
        if !category.isEmpty { query["category"] = category }
        return try await client.send(APIRequest(path: "/v1/rankings", query: query))
    }

    public func hotSearches() async throws(CinemacoreError) -> [String] {
        let response: SuggestionsResponse = try await client.send(
            APIRequest(path: "/v1/search/trending")
        )
        return response.items
    }

    public func discovery() async throws(CinemacoreError) -> [Subject] {
        let response: RelatedResponse = try await client.send(APIRequest(path: "/v1/discovery"))
        return response.items
    }

    public var supportsResourceDetectors: Bool { true }

    public func resourceDetectors(
        title: String,
        year: Int?,
        season: Int?,
        episode: Int?
    ) async throws(CinemacoreError) -> [ResourceDetector] {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var query = ["title": trimmed]
        if let year, year > 0 { query["year"] = String(year) }
        if let season, season > 0 { query["season"] = String(season) }
        if let episode, episode > 0 { query["episode"] = String(episode) }
        let response: ResourceListResponse = try await client.send(
            APIRequest(path: "/v1/resources", query: query)
        )
        return response.items
    }

    public func searchSubtitles(query: String) async throws(CinemacoreError) -> [CaptionHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let response: CaptionSearchResponse = try await client.send(
            APIRequest(path: "/v1/subtitles/search", query: ["q": trimmed])
        )
        return response.items
    }

    public func filters(subjectType: Int) async throws(CinemacoreError) -> [FilterGroup] {
        let response: FiltersResponse = try await client.send(
            APIRequest(path: "/v1/filters", query: ["subjectType": String(subjectType)])
        )
        return response.groups
    }

    public func browse(selection: FilterSelection) async throws(CinemacoreError) -> [Subject] {
        var query: [String: String] = [:]
        if !selection.genre.isEmpty { query["genre"] = selection.genre }
        if !selection.year.isEmpty { query["year"] = selection.year }
        let response: RelatedResponse = try await client.send(
            APIRequest(path: "/v1/browse", query: query)
        )
        return response.items
    }

    public func person(name: String) async throws(CinemacoreError) -> Person {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return Person(name: name) }
        return try await client.send(APIRequest(path: "/v1/person", query: ["name": trimmed]))
    }

    public func liveCountries() async throws(CinemacoreError) -> [LiveCountry] {
        let response: LiveCountriesResponse = try await client.send(
            APIRequest(path: "/v1/addons/live/countries")
        )
        return response.items
    }

    public func liveChannels(country: String, page: Int) async throws(CinemacoreError) -> LiveChannelPage {
        try await client.send(APIRequest(
            path: "/v1/addons/live/channels",
            query: ["country": country.uppercased(), "page": String(page)]
        ))
    }

    public func playInfo(
        subjectID: String,
        season: Int?,
        episode: Int?
    ) async throws(CinemacoreError) -> PlayInfo {
        var query = ["subjectId": subjectID]
        if let season { query["season"] = String(season) }
        if let episode { query["episode"] = String(episode) }
        return try await client.send(APIRequest(path: "/v1/play", query: query))
    }

    public func suggestions(for query: String) async throws(CinemacoreError) -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let response: SuggestionsResponse = try await client.send(
            APIRequest(path: "/v1/search/suggestions", query: ["q": trimmed])
        )
        return response.items
    }

    // Wire envelopes.

    struct SearchResponse: Decodable, Sendable { let items: [Subject] }
    struct SeasonsResponse: Decodable, Sendable { let seasons: [Season] }
    struct SuggestionsResponse: Decodable, Sendable { let items: [String] }
    struct RelatedResponse: Decodable, Sendable { let items: [Subject] }
    struct ResourceListResponse: Decodable, Sendable { let items: [ResourceDetector] }
    struct CaptionSearchResponse: Decodable, Sendable { let items: [CaptionHit] }
    struct FiltersResponse: Decodable, Sendable { let groups: [FilterGroup] }
    struct LiveCountriesResponse: Decodable, Sendable { let items: [LiveCountry] }
}

/// Shared chip matching for browse: unknown values simply match nothing, while
/// a decade such as "2010s" matches its ten-year range.
enum FilterMatcher {
    static func matches(_ subject: Subject, selection: FilterSelection) -> Bool {
        let genre = selection.genre.trimmingCharacters(in: .whitespaces).lowercased()
        let year = selection.year.trimmingCharacters(in: .whitespaces)
        if !genre.isEmpty && genre != "all" {
            guard subject.genres.contains(where: { $0.lowercased() == genre }) else { return false }
        }
        if !year.isEmpty && year.lowercased() != "all" {
            guard let subjectYear = subject.year else { return false }
            if year.hasSuffix("s"), let start = Int(year.dropLast()) {
                guard subjectYear >= start && subjectYear < start + 10 else { return false }
            } else if let wanted = Int(year) {
                guard subjectYear == wanted else { return false }
            } else {
                return false
            }
        }
        return true
    }
}

/// Picks the catalog source at launch.
///
/// Built-in is the default and involves no gateway at all: the app talks to
/// MovieBox directly in native Swift. The gateway is a deliberate override for a
/// user running the Go core on purpose — a failed probe in built-in mode is not
/// a fault, so it must not be worded like one.
public struct CatalogResolver: Sendable {
    public struct Resolution: Sendable {
        public let repository: any CatalogRepository
        /// Human-readable reason, surfaced in Settings.
        public let note: String
        /// False when the source could not resolve and the app is offline.
        public let isAvailable: Bool

        public init(repository: any CatalogRepository, note: String, isAvailable: Bool = true) {
            self.repository = repository
            self.note = note
            self.isAvailable = isAvailable
        }
    }

    /// How the app gets its catalog.
    public enum SourceMode: String, Codable, Sendable, CaseIterable {
        /// Native Swift, direct to MovieBox. Default.
        case builtIn
        /// Native Swift, direct to StreamHype's sources (TMDB + web embeds).
        case streamHype
        /// The HTTP gateway, chosen deliberately by the user.
        case gateway
    }

    private let mode: SourceMode
    private let gatewayURL: URL?
    private let region: String
    private let probe: @Sendable (URL) async -> Bool
    public init(
        mode: SourceMode = .builtIn,
        gatewayURL: URL? = nil,
        region: String = ProviderRegion.defaultCode,
        probe: @escaping @Sendable (URL) async -> Bool = { url in
            await APIClient(baseURL: url, timeout: 4).isReachable()
        }
    ) {
        self.mode = mode
        self.gatewayURL = gatewayURL
        self.region = ProviderRegion.code(region)
        self.probe = probe
    }

    public func resolve() async -> Resolution {
        switch mode {
        case .gateway:
            guard let gatewayURL else {
                return Resolution(
                    repository: UnavailableCatalogRepository(error: .offline),
                    note: "Gateway URL is not set",
                    isAvailable: false
                )
            }
            let reachable = await probe(gatewayURL)
            if Task.isCancelled {
                return Resolution(
                    repository: UnavailableCatalogRepository(error: .cancelled),
                    note: "Catalog probe cancelled",
                    isAvailable: false
                )
            }
            if reachable {
                return Resolution(
                    repository: RemoteCatalogRepository(
                        client: APIClient(baseURL: gatewayURL, timeout: 4)
                    ),
                    note: "Gateway · \(gatewayURL.host() ?? gatewayURL.absoluteString)"
                )
            }
            return Resolution(
                repository: UnavailableCatalogRepository(error: .offline),
                note: "Network isn't available · gateway not answering",
                isAvailable: false
            )

        case .builtIn:
            // The native provider fails over hosts itself and surfaces its own
            // errors. When it cannot bootstrap, there is no catalogue to show.
            let session = MovieBoxSession(timeout: 6, region: region)
            do {
                _ = try await session.guestLogin()
                return Resolution(
                    repository: MovieBoxCatalogRepository(session: MovieBoxSession(region: region)),
                    note: "MovieBox"
                )
            } catch {
                if Task.isCancelled {
                    return Resolution(
                        repository: UnavailableCatalogRepository(error: .cancelled),
                        note: "Catalog probe cancelled",
                        isAvailable: false
                    )
                }
                let unavailable: CinemacoreError
                switch error {
                case .transport(let code):
                    unavailable = code == .cancelled ? .cancelled : .offline
                case .noHosts:
                    unavailable = .offline
                case .badResponse:
                    unavailable = .decoding("The provider sent an unexpected response.")
                case .http(let status, let body):
                    unavailable = .http(status: status, code: nil, message: body)
                }
                return Resolution(
                    repository: UnavailableCatalogRepository(error: unavailable),
                    note: "Network isn't available",
                    isAvailable: false
                )
            }

        case .streamHype:
            // A missing key is the one thing that would fail every call, so it
            // is reported here rather than as an empty catalog.
            guard let apiKey = StreamHypeCatalogRepository.configuredAPIKey else {
                return Resolution(
                    repository: UnavailableCatalogRepository(
                        error: .upstream("StreamHype needs a TMDB API key.")
                    ),
                    note: "StreamHype needs a TMDB API key",
                    isAvailable: false
                )
            }
            return Resolution(
                repository: StreamHypeCatalogRepository(apiKey: apiKey),
                note: "StreamHype · TMDB · web playback"
            )
        }
    }
}
