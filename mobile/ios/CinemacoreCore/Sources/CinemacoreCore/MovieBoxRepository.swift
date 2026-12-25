import Foundation

/// A `CatalogRepository` that talks to the MovieBox gateway directly, in native
/// Swift, with no gateway server involved.
///
/// A port of `core/provider/moviebox/moviebox.go`, which is the reference
/// implementation this must stay in step with. This is what lets the app run
/// standalone — the default source — with the HTTP gateway available only as a
/// deliberate override.
public struct MovieBoxCatalogRepository: CatalogRepository {
    private let session: MovieBoxSession

    public init(session: MovieBoxSession = MovieBoxSession()) {
        self.session = session
    }

    public var sourceName: String { "MovieBox" }

    public func home() async throws(CinemacoreError) -> Page {
        // home/v2/get-list answers 404 on every live host; the reference proxy
        // resolves it to tab-operating, so try the documented route first for a
        // cluster that serves it, then its resolution (Go Home()).
        if let page = try? await homeRails(
            path: "/home/v2/get-list",
            method: "POST",
            body: #"{"categoryId":1,"page":1,"pageSize":24}"#
        ), !page.isEmpty {
            return page
        }
        if let page = try? await homeRails(
            path: "/wefeed-mobile-bff/tab-operating?page=1&tabId=1&version=",
            method: "GET",
            body: nil
        ), !page.isEmpty {
            return page
        }
        // The single ranked feed is a last resort that keeps home answering.
        let daily: Envelope<ItemsPage> = try await envelope(
            "POST", "/wefeed-mobile-bff/subject-api/daily-movie-rec",
            body: #"{"page":1,"pageSize":20}"#
        )
        return Page(sections: [
            Section(title: "Top Picks", items: (daily.data?.items ?? []).map(\.subject))
        ])
    }

    public func search(_ query: String) async throws(CinemacoreError) -> [Subject] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let body = #"{"keyword":"\#(escaped(trimmed))","q":"\#(escaped(trimmed))","type":0,"page":1,"pageSize":20}"#
        let page: Envelope<ItemsPage> = try await envelope(
            "POST", "/wefeed-mobile-bff/subject-api/search", body: body
        )
        return (page.data?.items ?? []).map(\.subject)
    }

    public func detail(id: String) async throws(CinemacoreError) -> Subject {
        let out: Envelope<WireSubject> = try await envelope(
            "GET", "/wefeed-mobile-bff/subject-api/get?subjectId=\(id)"
        )
        guard let subject = out.data else { throw .upstream("Unknown title.") }
        return subject.subject
    }

    public func related(subjectID: String) async throws(CinemacoreError) -> [Subject] {
        let out: Envelope<RelatedPage> = try await envelope(
            "POST",
            "/wefeed-mobile-bff/subject-api/play-related-rec",
            body: #"{"subjectId":"\#(escaped(subjectID))"}"#
        )
        // `cards` drops entries with no subject id, which the live list does
        // contain; Go's `tabSubject` applies the same guard.
        return HomeSubject.cards(out.data?.items)
    }

    public func rankings(category: String, page: Int) async throws(CinemacoreError) -> Ranking {
        let chip = category.isEmpty ? "all" : category
        let out: Envelope<RankingPage> = try await envelope(
            "GET",
            "/wefeed-mobile-bff/tab/ranking-list?tabId=1&categoryType=\(escaped(chip))&page=\(max(1, page))&perPage=20"
        )
        // Three containers appear across builds; whichever is present wins, and
        // the id-less entries the live list contains are dropped by `cards`.
        let raws = out.data?.items ?? out.data?.list ?? out.data?.rankings
        return Ranking(
            category: chip,
            categories: (out.data?.categories ?? []).compactMap(\.category),
            items: HomeSubject.cards(raws)
        )
    }

    public func hotSearches() async throws(CinemacoreError) -> [String] {
        let out: Envelope<Suggest> = try await envelope(
            "GET",
            "/wefeed-mobile-bff/subject-api/search-rank"
        )
        return (out.data?.items ?? [])
            .compactMap { $0.word?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    public func discovery() async throws(CinemacoreError) -> [Subject] {
        let out: Envelope<ItemsPage> = try await envelope(
            "POST",
            "/wefeed-mobile-bff/subject-api/daily-movie-rec",
            body: #"{"page":1,"pageSize":20}"#
        )
        return (out.data?.items ?? []).map(\.subject)
    }

    public func searchSubtitles(query: String) async throws(CinemacoreError) -> [CaptionHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let out: Envelope<SubtitleSearchWire> = try await envelope(
            "GET",
            "/wefeed-mobile-bff/subject-api/subtitle-search?q=\(escaped(trimmed))"
        )
        return (out.data?.items ?? out.data?.list ?? []).compactMap { hit in
            guard !hit.url.isEmpty else { return nil }
            return CaptionHit(
                title: hit.title,
                lang: hit.lang ?? hit.lan ?? hit.language ?? "",
                name: hit.lanName ?? hit.languageName ?? hit.name,
                url: hit.url,
                format: hit.format ?? captionFormat(hit.url),
                release: hit.release ?? hit.releaseName
            )
        }
    }

    public func filters(subjectType: Int) async throws(CinemacoreError) -> [FilterGroup] {
        let out: Envelope<FilterSchemaWire> = try await envelope(
            "GET",
            "/wefeed-mobile-bff/subject-api/filter-items?page=1&pageSize=24"
        )
        var groups: [FilterGroup] = []
        for typeList in out.data?.typeList ?? [] where subjectType == 0 || typeList.subjectType == subjectType {
            for item in typeList.items ?? [] {
                guard let key = item.filterType, !key.isEmpty, let values = item.filterVals, !values.isEmpty else { continue }
                groups.append(FilterGroup(key: key, title: item.title ?? key, values: values))
            }
        }
        return groups
    }

    public func browse(selection: FilterSelection) async throws(CinemacoreError) -> [Subject] {
        let page = try await home()
        var seen = Set<String>()
        return page.sections.flatMap(\.items).filter { subject in
            guard !subject.id.isEmpty, seen.insert(subject.id).inserted else { return false }
            return FilterMatcher.matches(subject, selection: selection)
        }.sorted { $0.title < $1.title }
    }

    public func liveCountries() async throws(CinemacoreError) -> [LiveCountry] {
        let out: Envelope<LiveCountriesWire> = try await envelope(
            "GET",
            "/wefeed-mobile-bff/live/tv-country-list"
        )
        return (out.data?.items ?? []).compactMap { item in
            let code = (item.countryCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !code.isEmpty else { return nil }
            return LiveCountry(code: code, name: item.countryName ?? "", flag: item.countryFlag)
        }
    }

    public func liveChannels(country: String, page: Int) async throws(CinemacoreError) -> LiveChannelPage {
        let code = country.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let safePage = min(max(page, 1), 200)
        let out: Envelope<LiveChannelPageWire> = try await envelope(
            "GET",
            "/wefeed-mobile-bff/live/tv-channel-list-by-country?countryCode=\(code)&page=\(safePage)"
        )
        let items = (out.data?.items ?? []).compactMap(\.channel)
        return LiveChannelPage(
            items: items,
            page: safePage,
            hasMore: out.data?.pager?.hasMore ?? false,
            total: nil
        )
    }

    public func person(name: String) async throws(CinemacoreError) -> Person {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return Person(name: name) }
        var titles: [Subject] = []
        var seen = Set<String>()
        var role: String?
        var avatar: String?
        let page = try await home()
        var pool = page.sections.flatMap(\.items)
        if let curated = try? await discovery() { pool.append(contentsOf: curated) }
        for subject in pool where !subject.id.isEmpty && seen.insert(subject.id).inserted {
            guard let member = subject.cast.first(where: { $0.name.caseInsensitiveCompare(wanted) == .orderedSame }) else { continue }
            titles.append(subject)
            if role == nil { role = member.role }
            if avatar == nil { avatar = member.avatar }
        }
        let unique = titles.sorted { $0.title < $1.title }
        return Person(name: wanted, role: role, avatar: avatar, titles: unique)
    }

    public func seasons(subjectID: String) async throws(CinemacoreError) -> [Season] {
        let info: Envelope<SeasonInfo> = try await envelope(
            "GET", "/wefeed-mobile-bff/subject-api/season-info?subjectId=\(subjectID)"
        )
        // Rebuild rather than mutate: Season.episodes is immutable, and the
        // resource listing is the only endpoint carrying episode durations.
        let durations = (try? await episodeDurations(subjectID)) ?? [:]
        return (info.data?.seasons ?? []).compactMap { wire in
            guard let season = wire.season else { return nil }
            return Season(
                number: season.number,
                episodes: season.episodes.map { episode in
                    guard let seconds = durations[episodeKey(episode.season, episode.number)] else {
                        return episode
                    }
                    return Episode(
                        subjectID: episode.subjectID,
                        season: episode.season,
                        number: episode.number,
                        title: episode.title,
                        duration: episode.duration,
                        durationSeconds: seconds,
                        still: episode.still
                    )
                }
            )
        }
    }

    public func playInfo(
        subjectID: String,
        season: Int?,
        episode: Int?
    ) async throws(CinemacoreError) -> PlayInfo {
        var path = "/wefeed-mobile-bff/subject-api/play-info?subjectId=\(subjectID)"
        if let season, season > 0 { path += "&se=\(season)" }
        if let episode, episode > 0 { path += "&ep=\(episode)" }

        // A failed native call must not skip the H5 rung: the native ladder is
        // a fallback, not a gate on the newer web play route.
        var nativeStreamsEmpty = true
        var nativePreviewOnly = false
        var nativePrimary: PlayInfo?
        var nativeDuration: Int?
        do {
            let info: Envelope<PlayInfoWire> = try await envelope("GET", path)
            nativeStreamsEmpty = info.data?.streams.isEmpty ?? true
            nativeDuration = longestUsableDuration(from: info.data)
            // A play-info whose longest usable stream is a short preview is
            // not a real answer: the TV BFF usually holds the full cut
            // (Genga-World LocalMovieBoxServer.kt:1640-1830).
            nativePreviewOnly = (nativeDuration ?? 0) > 0 && nativeDuration! <= 960
            if !nativePreviewOnly, let primary = primaryStreams(from: info.data) {
                nativePrimary = primary
            }
            if let nativePrimary {
                return await withCaptions(nativePrimary, subjectID: subjectID, season: season, episode: episode)
            }
        } catch {
            // The provider being unreachable must keep its own error. Only a
            // provider-side gap (like the decoy or a 441) falls through to H5.
            switch error {
            case .offline, .timedOut, .cancelled, .locked:
                throw error
            default:
                break
            }
        }
        // TV BFF rung: when play-info served only the decoy or a short
        // preview (nativePrimary stays nil), the TV app's play-info/v2 still
        // lists the real media (Genga-World LocalMovieBoxServer.kt:1745-1800).
        if nativePrimary == nil,
           let tv = await session.tvPlayStreams(
               subjectID: subjectID,
               season: season,
               episode: episode
           ), !tv.isEmpty {
            return await withCaptions(
                PlayInfo(streams: tv, subtitles: []),
                subjectID: subjectID,
                season: season,
                episode: episode
            )
        }
        // The web H5 endpoint still returns real signed MP4s while play-info
        // answers with the decoy. It needs the detail page slug, so look that
        // up once and keep UGC/resource as the fallback if it misses.
        if let detailPath = await detailPagePath(subjectID: subjectID),
           let web = await session.webPlayStreams(
               subjectID: subjectID,
               season: season,
               episode: episode,
               detailPath: detailPath
           ), !web.isEmpty {
            return await withCaptions(
                PlayInfo(streams: web, subtitles: []),
                subjectID: subjectID,
                season: season,
                episode: episode
            )
        }
        // Rung 3: the UGC download endpoints are the only recovery when
        // signCookie is empty (LocalMovieBoxServer.kt:835-940).
        if let ugc = try? await ugcBypass(subjectID: subjectID, season: season, episode: episode),
           !ugc.isEmpty {
            return await withCaptions(ugc, subjectID: subjectID, season: season, episode: episode)
        }
        // Rung 4: the resource listing as a second mirror source.
        if let resource = try? await resourceStream(subjectID: subjectID, season: season, episode: episode),
           !resource.isEmpty {
            return await withCaptions(resource, subjectID: subjectID, season: season, episode: episode)
        }
        // Never a decoy: an unplayable title fails honestly. The placeholder
        // clip is not evidence of a region lock (docs/PLAN-region-lockout.md
        // §2.1) - only a provider 403/451 is, and `map` already reports that
        // as `.locked` - so this stays a retryable source gap.
        throw CinemacoreError.upstream(
            nativeStreamsEmpty
                ? "No playback source for this title."
                : "The provider is not offering this title right now. Try again later."
        )
    }

    /// The title's web detail page slug, required by H5 play. The native
    /// `/subject-api/get` payload now carries an empty `detailUrl`, so the H5
    /// BFF detail endpoint is the authoritative lookup.
    private func detailPagePath(subjectID: String) async -> String? {
        await session.webDetailPath(subjectID: subjectID)
    }

    /// Attaches the title's caption tracks to a resolved stream payload.
    ///
    /// The gateway publishes captions from a separate endpoint keyed on a
    /// resource id, so `/play-info` never carries them. Without this the
    /// player's subtitle sheet is permanently empty on the built-in source —
    /// the captions exist upstream and nothing ever asked for them.
    /// Best effort: a caption call that fails leaves the streams untouched.
    private func withCaptions(
        _ info: PlayInfo,
        subjectID: String,
        season: Int?,
        episode: Int?
    ) async -> PlayInfo {
        guard let tracks = try? await subtitleTracks(
            subjectID: subjectID,
            season: season,
            episode: episode
        ), !tracks.isEmpty
        else { return info }
        return PlayInfo(streams: info.streams, subtitles: tracks)
    }

    public func suggestions(for query: String) async throws(CinemacoreError) -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let out: Envelope<Suggest> = try await envelope(
            "GET", "/wefeed-mobile-bff/subject-api/search-suggest?keyword=\(escaped(trimmed))"
        )
        return (out.data?.items ?? []).compactMap(\.word).filter { !$0.isEmpty }
    }

    // MARK: - Rungs 1-2: map play-info, never a decoy

    /// The longest usable stream duration in seconds, or `nil` when unknown.
    /// Decoys are skipped so a 23-second notice never masks a real source.
    private func longestUsableDuration(from info: PlayInfoWire?) -> Int? {
        guard let info else { return nil }
        var longest: Int?
        for stream in info.streams {
            let target = StreamRecovery.manifest(fromSignCookie: stream.signCookie ?? "")
                ?? (StreamRecovery.isUsable(stream.url ?? "") ? stream.url : nil)
            guard target != nil, let duration = stream.duration, duration > 0 else { continue }
            if longest == nil || duration > longest! {
                longest = duration
            }
        }
        return longest
    }

    private func primaryStreams(from info: PlayInfoWire?) -> PlayInfo? {
        guard let info else { return nil }
        var renditions: [StreamRendition] = []
        var seen = Set<String>()
        var url: String?
        var cookie: String?

        for stream in info.streams {
            // An audio-only entry is not a playable source: handed to
            // `AVPlayer` it plays sound over a black surface, which the viewer
            // reads as a broken player. `format`/`codecName` are the only fields
            // that say so before the bytes are fetched.
            guard PlaybackSourcePolicy.isVideoStream(
                format: stream.format,
                codec: stream.codecName,
                url: stream.url
            ) else { continue }
            // Rung 1: the signed cookie carries the real CDN prefix and
            // outranks the advertised URL.
            let target = StreamRecovery.manifest(fromSignCookie: stream.signCookie ?? "")
                ?? (StreamRecovery.isUsable(stream.url ?? "") ? stream.url : nil)
            guard let target else { continue }
            if url == nil {
                url = target
                cookie = stream.signCookie
            }
            for rendition in StreamRecovery.renditions(
                url: target,
                resolutions: stream.resolutions ?? "",
                size: stream.size,
                cookie: stream.signCookie,
                codec: stream.codecName
            ) {
                let key = rendition.quality + "\u{0}" + rendition.url
                if seen.insert(key).inserted {
                    renditions.append(rendition)
                }
            }
        }
        guard let url else { return nil }
        if renditions.isEmpty {
            renditions = [StreamRendition(quality: "Auto", url: url, size: nil, cookie: cookie)]
        }
        return PlayInfo(
            streams: renditions.sorted {
                StreamRecovery.resolutionRank($0.quality) > StreamRecovery.resolutionRank($1.quality)
            },
            subtitles: []
        )
    }

    // MARK: - Rung 3: UGC bypass

    private func ugcBypass(subjectID: String, season: Int?, episode: Int?) async throws -> PlayInfo {
        let first: Envelope<UGCFirst> = try await envelope(
            "GET", "/wefeed-mobile-bff/ugc/video/first-by-subject?subjectId=\(subjectID)"
        )
        var resources: [UGCResource] = []
        if let collection = first.data?.belongToCollection?.collectionId, !collection.isEmpty {
            resources = try await ugcCollection(collectionID: collection, season: season, episode: episode)
        }
        // A single video under a collection subject is the show itself, i.e.
        // episode 1; for a later episode it is the same wrong-episode source
        // the collection matcher refuses, so it stays out of the way.
        if resources.isEmpty, (episode ?? 0) <= 1,
           let videoID = first.data?.ugcVideoId, !videoID.isEmpty {
            let download: Envelope<UGCDownload> = try await envelope(
                "GET", "/wefeed-mobile-bff/ugc/video/download?ugcVideoId=\(videoID)"
            )
            for item in download.data?.items ?? [] {
                resources.append(contentsOf: item.resources ?? [])
            }
        }
        return ugcPlayInfo(resources)
    }

    /// Matches the requested episode inside a UGC collection by its `S{se}EP{ep}`
    /// marker, falling back to the first item for episode 1 (Kotlin :864-890).
    ///
    /// Collections are ordered by episode and can be longer than one page, so
    /// every page is read until the marker is found or the pager stops.
    private func ugcCollection(collectionID: String, season: Int?, episode: Int?) async throws -> [UGCResource] {
        let se = max(season ?? 1, 1)
        let ep = max(episode ?? 1, 1)
        var bare: [UGCResource]?
        var first: [UGCResource]?
        var marked = false
        for page in 1...StreamRecovery.ugcPageLimit {
            guard let download: Envelope<UGCDownload> = try? await envelope(
                "GET",
                "/wefeed-mobile-bff/ugc/collection/download-list" +
                    "?collectionId=\(collectionID)&page=\(page)&perPage=\(StreamRecovery.ugcPageSize)"
            ) else { break }
            let items = download.data?.items ?? []
            if page == 1 {
                first = items.first?.resources ?? []
            }
            for item in items {
                if Self.ugcHasEpisodeMarker(epTitle: item.epTitle, title: item.title) {
                    marked = true
                }
                switch Self.ugcMarkerRank(
                    epTitle: item.epTitle,
                    title: item.title,
                    season: se,
                    episode: ep
                ) {
                case 2:
                    return item.resources ?? []
                case 1:
                    // Remembered, not returned: a later item may name the season
                    // and episode exactly and outrank a bare episode marker.
                    if bare == nil { bare = item.resources ?? [] }
                default:
                    break
                }
            }
            // A first page with no episode marker is one video, not an episode
            // tree: paging further cannot identify the episode.
            if page == 1, !marked {
                if ep == 1, let first { return first }
                return []
            }
            if download.data?.pager?.hasMore != true { break }
        }
        if let bare { return bare }
        return []
    }

    /// How strongly one collection item names the requested episode: `2` for a
    /// fully qualified `S{se}EP{ep}`, `1` for a bare `E{ep}`, `0` for neither.
    ///
    /// The rank lets an exact marker beat a bare one regardless of item order.
    /// `epTitle` is the dedicated marker field: when it names an episode, a
    /// contradictory title must not lend that item a different number.
    static func ugcMarkerRank(epTitle: String?, title: String?, season: Int, episode: Int) -> Int {
        let primary = (epTitle ?? "").uppercased()
        if hasEpisodeMarkerToken(primary) {
            return markerRank(in: primary, season: season, episode: episode)
        }
        let fallback = (title ?? "").uppercased()
        guard hasEpisodeMarkerToken(fallback) else { return 0 }
        return markerRank(in: fallback, season: season, episode: episode)
    }

    /// Whether any field carries an episode marker at all.
    ///
    /// Episode 1 may fall back to the first item, but only for a collection with
    /// no markers: a marked collection that does not name episode 1 is a
    /// mismatch, not an invitation to play the first episode.
    static func ugcHasEpisodeMarker(epTitle: String?, title: String?) -> Bool {
        hasEpisodeMarkerToken((epTitle ?? "").uppercased())
            || hasEpisodeMarkerToken((title ?? "").uppercased())
    }

    private static func markerRank(in hay: String, season: Int, episode: Int) -> Int {
        if containsNumberToken(hay, marker: "S\(season)EP\(episode)", digitBefore: false) {
            return 2
        }
        if containsNumberToken(hay, marker: "E\(episode)", digitBefore: true) {
            return 1
        }
        return 0
    }

    private static func hasEpisodeMarkerToken(_ hay: String) -> Bool {
        var index = hay.startIndex
        while index < hay.endIndex {
            if hay[index] == "E" {
                var next = hay.index(after: index)
                // `S1EP2` spells its marker with the E and P adjacent.
                if next < hay.endIndex, hay[next] == "P" {
                    next = hay.index(after: next)
                }
                if next < hay.endIndex, hay[next].isNumber { return true }
            }
            index = hay.index(after: index)
        }
        return false
    }

    /// `true` when `marker` is a complete token: a longer number after it names
    /// a different episode (`E1` inside `S1EP10`), and a preceding letter means
    /// it is part of a word. A digit may precede a bare `E` because `S1E2`
    /// spells the season directly before it.
    private static func containsNumberToken(_ hay: String, marker: String, digitBefore: Bool) -> Bool {
        var search = hay.startIndex
        while let range = hay.range(of: marker, range: search..<hay.endIndex) {
            let beforeOK: Bool
            if range.lowerBound == hay.startIndex {
                beforeOK = true
            } else {
                let before = hay[hay.index(before: range.lowerBound)]
                beforeOK = digitBefore || (!before.isLetter && !before.isNumber)
            }
            let afterOK = range.upperBound == hay.endIndex
                || !hay[range.upperBound].isNumber
            if beforeOK, afterOK { return true }
            search = range.upperBound
        }
        return false
    }

    private func ugcPlayInfo(_ resources: [UGCResource]) -> PlayInfo {
        var renditions: [StreamRendition] = []
        var seen = Set<String>()
        for resource in resources where StreamRecovery.isUsable(resource.url ?? "")
            && PlaybackSourcePolicy.isVideoStream(format: nil, codec: nil, url: resource.url) {
            for label in StreamRecovery.splitList(resource.resolutions ?? "") {
                let key = label + "\u{0}" + (resource.url ?? "")
                if seen.insert(key).inserted {
                    renditions.append(
                        StreamRendition(
                            quality: label,
                            url: resource.url ?? "",
                            size: resource.size,
                            cookie: resource.signCookie,
                            codec: resource.codecName
                        )
                    )
                }
            }
        }
        return PlayInfo(
            streams: renditions.sorted {
                StreamRecovery.resolutionRank($0.quality) > StreamRecovery.resolutionRank($1.quality)
            },
            subtitles: []
        )
    }

    // MARK: - Rung 4: resource re-resolve

    private func resourceStream(subjectID: String, season: Int?, episode: Int?) async throws -> PlayInfo {
        let listing = try await resources(subjectID: subjectID, season: season, episode: episode)
        let items = Self.resourcesForEpisode(listing, season: season, episode: episode)
        var renditions: [StreamRendition] = []
        var seen = Set<String>()
        for item in items where StreamRecovery.isUsable(item.resourceLink ?? "")
            && PlaybackSourcePolicy.isVideoStream(format: nil, codec: nil, url: item.resourceLink) {
            let label = String(item.resolution)
            let key = label + "\u{0}" + (item.resourceLink ?? "")
            if seen.insert(key).inserted {
                renditions.append(
                    StreamRendition(
                        quality: label,
                        url: item.resourceLink ?? "",
                        size: item.size,
                        cookie: nil,
                        codec: item.codecName
                    )
                )
            }
        }
        return PlayInfo(
            streams: renditions.sorted {
                StreamRecovery.resolutionRank($0.quality) > StreamRecovery.resolutionRank($1.quality)
            },
            subtitles: []
        )
    }

    /// Narrows an unfiltered resource listing to the requested episode.
    ///
    /// The live cluster ignores `se`/`ep` on that endpoint, so without this every
    /// episode resolves to the listing's first item. A request that names no
    /// episode — a movie, or the season-duration scan — keeps the whole tree.
    static func resourcesForEpisode(
        _ items: [ResourceItem],
        season: Int?,
        episode: Int?
    ) -> [ResourceItem] {
        guard let episode, episode > 0 else { return items }
        let requestedSeason = (season ?? 0) > 0 ? season : nil
        return items.filter { item in
            guard item.ep == episode else { return false }
            guard let requestedSeason else { return true }
            return item.se == requestedSeason
        }
    }

    /// Pages the per-title resource listing. The listing is unfiltered by se/ep
    /// on the live cluster, so callers may pass nil for the whole tree.
    private func resources(subjectID: String, season: Int?, episode: Int?) async throws(CinemacoreError) -> [ResourceItem] {
        var path = "/wefeed-mobile-bff/subject-api/resource?subjectId=\(subjectID)"
        if let season, season > 0 { path += "&se=\(season)" }
        if let episode, episode > 0 { path += "&ep=\(episode)" }
        var out: [ResourceItem] = []
        for page in 1...StreamRecovery.resourcePageLimit {
            let listing: Envelope<ResourcePage> = try await envelope(
                "GET", "\(path)&page=\(page)&perPage=\(StreamRecovery.resourcePageSize)"
            )
            out.append(contentsOf: listing.data?.list ?? [])
            if listing.data?.pager?.hasMore != true { break }
        }
        return out
    }

    private func episodeDurations(_ subjectID: String) async throws -> [String: Int] {
        let items = try await resources(subjectID: subjectID, season: nil, episode: nil)
        var durations: [String: Int] = [:]
        for item in items where item.duration > 0 {
            let key = episodeKey(item.se, item.ep)
            if durations[key] == nil {
                durations[key] = item.duration
            }
        }
        return durations
    }

    private func episodeKey(_ season: Int, _ episode: Int) -> String {
        "\(season)-\(episode)"
    }

    // MARK: - Subtitles

    /// External caption tracks for one episode.
    ///
    /// The endpoint is keyed on a *resource* id, not on the title, so the id has
    /// to be the one for the episode being played. See ``captionResourceID``.
    ///
    /// `season` is sent as `se` alongside `episode`. The endpoint documents both
    /// and the client sent only the episode, which leaves a series ambiguous
    /// across seasons.
    public func subtitleTracks(
        subjectID: String,
        season: Int? = nil,
        episode: Int? = nil
    ) async throws(CinemacoreError) -> [SubtitleTrack] {
        guard let rid = try await captionResourceID(
            subjectID: subjectID, season: season, episode: episode
        ), !rid.isEmpty
        else { return [] }
        var path = "/wefeed-mobile-bff/subject-api/get-ext-captions?subjectId=\(subjectID)&resourceId=\(rid)"
        if let season, season > 0 { path += "&se=\(season)" }
        if let episode, episode > 0 { path += "&episode=\(episode)" }
        let out: Envelope<Captions> = try await envelope("GET", path)
        return (out.data?.extCaptions ?? []).compactMap { caption in
            guard let raw = caption.url, !raw.isEmpty else { return nil }
            // The gateway returns protocol-relative caption URLs (`//cacdn…`)
            // on some hosts. Handed to `URL(string:)` verbatim they have no
            // scheme, so the player cannot fetch them and the track silently
            // renders nothing — the "subtitle never appears" case. The Go core
            // promotes these too; this is the same rule.
            let url = raw.hasPrefix("//") ? "https:" + raw : raw
            return SubtitleTrack(
                language: firstNonEmpty(caption.lanName, caption.lan),
                url: url,
                format: captionFormat(url),
                provider: .provider
            )
        }
    }

    /// The resource id whose captions belong to the episode being played.
    ///
    /// The title payload carries `resourceDetectors` for the title as a whole —
    /// in practice the first upload, which for a series is season one, episode
    /// one. Asking the caption endpoint for that id answered *every* episode
    /// with episode one's file, so episode three played subtitles that did not
    /// match its picture while the response looked perfectly valid. Opening the
    /// episode's own id first is what makes the answer episode-specific.
    ///
    /// The per-title resource listing is the only place that carries a separate
    /// id per episode, so it is consulted for a numbered episode and the title's
    /// detector is kept as the fallback for films and for a listing that names
    /// no id.
    private func captionResourceID(
        subjectID: String,
        season: Int?,
        episode: Int?
    ) async throws(CinemacoreError) -> String? {
        if let episode, episode > 0 {
            let listing = try await resources(
                subjectID: subjectID, season: season, episode: episode
            )
            let own = Self.resourcesForEpisode(listing, season: season, episode: episode)
                .compactMap(\.resourceId)
                .first { !$0.isEmpty }
            if let own { return own }
        }
        let detail: Envelope<WireSubject> = try await envelope(
            "GET", "/wefeed-mobile-bff/subject-api/get?subjectId=\(subjectID)"
        )
        return detail.data?.resourceDetectors?.first?.resourceId
    }

    // MARK: - Home rails

    private func homeRails(path: String, method: String, body: String?) async throws -> Page {
        let raw: Envelope<HomeRails> = try await envelope(method, path, body: body)
        var sections: [Section] = []
        for row in (raw.data?.items ?? []) + (raw.data?.list ?? []) {
            let items = row.allSubjects
            if !items.isEmpty {
                sections.append(Section(title: row.rowTitle.isEmpty ? "Section" : row.rowTitle, items: items))
            }
        }
        return Page(sections: sections)
    }

    // MARK: - Envelope handling

    /// One session call, as a result value rather than a throw.
    ///
    /// An async function that both declares a typed `throws(Error)` and contains
    /// a `do/catch` crashes the Swift 6.4.1 frontend during SIL lowering on
    /// Linux (reproduced minimally; see the progress notes). Returning a result
    /// keeps the typed surface at the protocol boundary without tripping the
    /// frontend, and the error mapping stays in one place.
    private enum RawResult {
        case data(Data)
        case failed(CinemacoreError)
    }

    private func raw(
        _ method: String,
        _ path: String,
        body: String?
    ) async -> RawResult {
        do {
            return .data(try await session.call(method, path, body: body))
        } catch {
            // `call` is typed-throws, so the binding is already a `SessionError`.
            return .failed(map(error))
        }
    }

    private func envelope<T: Decodable>(
        _ method: String,
        _ path: String,
        body: String? = nil
    ) async throws(CinemacoreError) -> Envelope<T> {
        let payload = await raw(method, path, body: body)
        let data: Data
        switch payload {
        case .data(let value): data = value
        case .failed(let error): throw error
        }
        do {
            return try JSONDecoder().decode(Envelope<T>.self, from: data)
        } catch {
            throw .decoding(String(describing: error))
        }
    }

    /// T-066: only a provider 403/451 is a region refusal; the decoy clip is
    /// still handled by StreamRecovery as "no source", never as locked.
    func map(_ error: MovieBoxSession.SessionError) -> CinemacoreError {
        switch error {
        case .noHosts:
            .offline
        case .transport(let code):
            .transport(code)
        case .http(let status, let body):
            if status == 403 || status == 451 {
                .locked(reason: "Not available in \(session.regionCode). Change the region in Settings.")
            } else {
                .http(status: status, code: nil, message: body)
            }
        case .badResponse:
            .upstream("The gateway returned an unreadable response.")
        }
    }

    // MARK: - Small helpers

    private func escaped(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// The extension of the caption file, defaulting to SRT when the path has
    /// none. `AVPlayer` only renders WebVTT, and the converter also accepts an
    /// already-WebVTT body, so an extensionless caption can safely be converted
    /// instead of being fed to the VTT parser raw.
    private func captionFormat(_ rawURL: String) -> String {
        guard let url = URL(string: rawURL) else { return "srt" }
        let filename = url.path.split(separator: "/").last.map(String.init) ?? ""
        guard !filename.isEmpty,
              let dot = filename.lastIndex(of: "."),
              dot != filename.startIndex
        else { return "srt" }
        let ext = String(filename[filename.index(after: dot)...]).lowercased()
        return ext.isEmpty || ext == "srt" ? "srt" : ext
    }
}
