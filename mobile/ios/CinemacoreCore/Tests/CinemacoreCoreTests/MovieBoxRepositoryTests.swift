import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import CinemacoreCore

/// A stub transport private to this suite.
///
/// `StubURLProtocol` in `CatalogRepositoryTests` is process-global and its
/// suite runs in parallel with this one, so sharing it would reset each other's
/// routes. This table is only touched by the serialized suite below.
final class MovieBoxStubURLProtocol: URLProtocol {
    struct Response: Sendable {
        var status: Int
        var body: Data
        var headers: [String: String]

        static func json(_ text: String, status: Int = 200) -> Response {
            Response(
                status: status,
                body: Data(text.utf8),
                headers: ["Content-Type": "application/json"]
            )
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var routes: [String: Response] = [:]
    /// Page-numbered routes for the paginated listings. Keyed by path, then by
    /// the request's `page` query value, so a test can prove a second page was
    /// asked for and answer it with a different body.
    nonisolated(unsafe) private static var pageRoutes: [String: [Int: Response]] = [:]
    nonisolated(unsafe) private static var failures: [String: URLError.Code] = [:]
    /// Answers already served, so a test can assert the query a route was
    /// called with instead of only that it was called.
    nonisolated(unsafe) private static var served: [String] = []

    static func reset() {
        lock.lock()
        defer { lock.unlock() }
        routes = [:]
        pageRoutes = [:]
        failures = [:]
        served = []
    }

    static func stub(_ path: String, _ response: Response) {
        lock.lock()
        defer { lock.unlock() }
        routes[path] = response
    }

    static func stub(_ path: String, page: Int, _ response: Response) {
        lock.lock()
        defer { lock.unlock() }
        pageRoutes[path, default: [:]][page] = response
    }

    static func requests() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return served
    }

    /// Answers the route the way a dead network does: no HTTP response at all.
    static func fail(_ path: String, _ code: URLError.Code) {
        lock.lock()
        defer { lock.unlock() }
        failures[path] = code
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.served.append(request.url?.absoluteString ?? "")
        let path = request.url?.path ?? ""
        var page: Int?
        if let url = request.url,
           let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems {
            page = items.first { $0.name == "page" }?.value.flatMap(Int.init)
        }
        let failure = Self.failures[path]
        let response = page.flatMap { Self.pageRoutes[path]?[$0] }
            ?? Self.routes[path]
            ?? .json(#"{"code":"not_found","message":"no stub route"}"#, status: 404)
        Self.lock.unlock()

        if let failure {
            client?.urlProtocol(self, didFailWithError: URLError(failure))
            return
        }

        guard let url = request.url,
              let http = HTTPURLResponse(
                  url: url,
                  statusCode: response.status,
                  httpVersion: "HTTP/1.1",
                  headerFields: response.headers
              )
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: response.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class MovieBoxWebStub: @unchecked Sendable {
    struct Call: Sendable {
        let url: String
        let headers: [(String, Data)]
    }

    private let lock = NSLock()
    private var stored: [Call] = []

    private func record(url: String, headers: [(String, Data)]) {
        lock.lock()
        stored.append(Call(url: url, headers: headers))
        lock.unlock()
    }

    var getter: RawHTTPGetter {
        { [self] url, headers, _ in
            record(url: url, headers: headers)
            if url.contains("/wefeed-h5api-bff/detail?") {
                return (200, Data(#"{"code":0,"data":{"subject":{"detailPath":"dune-slug"}}}"#.utf8))
            }
            if url.contains("/wefeed-h5api-bff/subject/play?") {
                return (
                    200,
                    Data(
                        #"{"code":0,"data":{"streams":[{"url":"https://cdn.test/dune-1080.mp4","resolutions":"1080","duration":7200,"size":"100"},{"url":"https://cdn.test/notice.mp4","resolutions":"720","duration":23}]}}"#.utf8
                    )
                )
            }
            return (404, Data())
        }
    }

    var calls: [Call] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

/// The gateway filters on the device identity: an IMEI-shaped 15-digit
/// `device_id` is answered 406 "find no content" by every content endpoint, so
/// the header must carry the 32-hex Android id shape.
@Suite("MovieBox identity")
struct MovieBoxIdentityTests {
    @Test("client info carries a 32-hex device id")
    func deviceIDShape() {
        let info = MovieBoxSession.Identity().clientInfo
        #expect(
            info.range(
                of: "\"device_id\":\"[0-9a-f]{32}\"",
                options: .regularExpression
            ) != nil
        )
    }
}

/// Episode selection through the real repository and wire decoding.
///
/// The gateway's resource listing is deliberately unfiltered by `se`/`ep` on the
/// live cluster, so these fixtures carry every episode in one list. Serialized
/// because `MovieBoxStubURLProtocol`'s route table is process-global.
@Suite("MovieBox episode selection", .serialized)
struct MovieBoxEpisodeSelectionTests {
    private func repository(rawHTTP: RawHTTPGetter? = nil) -> MovieBoxCatalogRepository {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MovieBoxStubURLProtocol.self]
        let session = MovieBoxSession(
            hosts: ["http://gateway.test"],
            cacheTTL: 0,
            session: URLSession(configuration: config),
            rawHTTP: rawHTTP ?? { _, _, _ in (404, Data()) }
        )
        return MovieBoxCatalogRepository(session: session)
    }

    /// Two resolutions for episode 2 prove the filter keeps the whole episode,
    /// while episodes 1 and 3 stay out of the result.
    private let unfilteredResources = #"""
    {"code":0,"message":"ok","data":{"pager":{"hasMore":false,"page":"1"},"list":[
    {"se":1,"ep":1,"duration":2700,"resolution":1080,"size":"1","resourceLink":"https://cdn.test/e1-1080.mp4","resourceId":"r1a"},
    {"se":1,"ep":2,"duration":2700,"resolution":720,"size":"2","resourceLink":"https://cdn.test/e2-720.mp4","resourceId":"r2a"},
    {"se":1,"ep":2,"duration":2700,"resolution":1080,"size":"3","resourceLink":"https://cdn.test/e2-1080.mp4","resourceId":"r2b"},
    {"se":1,"ep":3,"duration":2700,"resolution":1080,"size":"4","resourceLink":"https://cdn.test/e3-1080.mp4","resourceId":"r3a"},
    {"se":2,"ep":2,"duration":2700,"resolution":1080,"size":"5","resourceLink":"https://cdn.test/s2-e2-1080.mp4","resourceId":"r4a"}
    ]}}
    """#

    private let emptyResources = #"{"code":0,"data":{"pager":{"hasMore":false},"list":[]}}"#

    private func stubEmptyPlayInfo() {
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/subject-api/play-info",
            .json(#"{"code":0,"data":{"streams":[]}}"#)
        )
    }

    private func stubUnfilteredResources() {
        stubEmptyPlayInfo()
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/ugc/video/first-by-subject",
            .json(#"{"code":0,"data":{}}"#)
        )
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/subject-api/resource",
            .json(unfilteredResources)
        )
    }

    @Test("episode 2 resolves only episode 2's resources, highest resolution first")
    func episodeTwoResources() async throws {
        MovieBoxStubURLProtocol.reset()
        stubUnfilteredResources()

        let info = try await repository().playInfo(
            subjectID: "series-one",
            season: 1,
            episode: 2
        )

        #expect(info.streams.map(\.url) == [
            "https://cdn.test/e2-1080.mp4",
            "https://cdn.test/e2-720.mp4",
        ])
    }

    @Test("episode 3 does not fall back to the listing's first episode")
    func episodeThreeResources() async throws {
        MovieBoxStubURLProtocol.reset()
        stubUnfilteredResources()

        let info = try await repository().playInfo(
            subjectID: "series-two",
            season: 1,
            episode: 3
        )

        #expect(info.streams.map(\.url) == ["https://cdn.test/e3-1080.mp4"])
        #expect(info.streams.allSatisfy { $0.url.contains("/e1-") == false })
    }

    @Test("a movie request keeps every resource in the listing")
    func movieResources() async throws {
        MovieBoxStubURLProtocol.reset()
        stubUnfilteredResources()

        let info = try await repository().playInfo(
            subjectID: "movie-one",
            season: nil,
            episode: nil
        )

        #expect(Set(info.streams.map(\.url)) == [
            "https://cdn.test/e1-1080.mp4",
            "https://cdn.test/e2-720.mp4",
            "https://cdn.test/e2-1080.mp4",
            "https://cdn.test/e3-1080.mp4",
            "https://cdn.test/s2-e2-1080.mp4",
        ])
    }

    @Test("an episode missing from the listing yields no rung-4 source")
    func missingEpisodeDoesNotUseEpisodeOne() async {
        MovieBoxStubURLProtocol.reset()
        stubUnfilteredResources()

        do {
            _ = try await repository().playInfo(
                subjectID: "series-three",
                season: 1,
                episode: 4
            )
            Issue.record("expected no source for a missing episode, got success")
        } catch {
            if case .upstream = error {} else {
                Issue.record("expected .upstream, got \(error)")
            }
        }
    }

    /// The reported failure: a phone answered `play-info` with
    /// `NSURLErrorDomain Code=-1009`, and the whole `NSError` dump — URL,
    /// CFStream codes, task id — was shown as the reason, with no way to retry.
    @Test("a dead route is reported as offline, not as a raw NSError dump")
    func transportFailureIsOffline() async {
        MovieBoxStubURLProtocol.reset()
        MovieBoxStubURLProtocol.fail(
            "/wefeed-mobile-bff/subject-api/play-info",
            .notConnectedToInternet
        )

        do {
            _ = try await repository().playInfo(subjectID: "4631758689819579160", season: 1, episode: 1)
            Issue.record("expected a transport failure, got success")
        } catch {
            #expect(error == .offline)
            #expect(error.userMessage == "You appear to be offline.")
            #expect(error.isRetryable)
        }
    }

    /// The anti-piracy placeholder is a source gap, not a region lock: only a
    /// provider 403/451 is evidence of one (`docs/PLAN-region-lockout.md` §2.1).
    /// Reading the decoy as "not playable in your region" sent a viewer chasing
    /// a region setting that cannot change the answer.
    @Test("a decoy-only payload is a retryable source gap, not a region lock")
    func decoyIsNotRegionLock() async {
        MovieBoxStubURLProtocol.reset()
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/subject-api/play-info",
            .json(#"""
            {"code":0,"data":{"streams":[
            {"url":"https://macdn.aoneroom.com/other/2026/10/10/placeholder.mp4","resolutions":"1080","signCookie":""}
            ]}}
            """#)
        )
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/subject-api/resource",
            .json(emptyResources)
        )
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/ugc/video/first-by-subject",
            .json(#"{"code":0,"data":{}}"#)
        )

        do {
            _ = try await repository().playInfo(subjectID: "decoy-only", season: nil, episode: nil)
            Issue.record("expected the decoy to yield no source, got success")
        } catch {
            #expect(!error.requiresGate)
            #expect(error.isRetryable)
            #expect(error.userMessage == "The provider is not offering this title right now. Try again later.")
        }
    }

    @Test("a decoy play-info falls through to web H5 play with the detail slug")
    func decoyFallsThroughToWebPlay() async throws {
        MovieBoxStubURLProtocol.reset()
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/subject-api/play-info",
            .json(#"""
            {"code":0,"data":{"streams":[
            {"url":"https://macdn.aoneroom.com/other/2026/10/10/placeholder.mp4","resolutions":"1080","signCookie":""}
            ]}}
            """#)
        )
        let web = MovieBoxWebStub()

        let info = try await repository(rawHTTP: web.getter).playInfo(
            subjectID: "9048868765454191080",
            season: nil,
            episode: nil
        )

        #expect(info.streams.map(\.url) == ["https://cdn.test/dune-1080.mp4"])
        #expect(info.streams.map(\.quality) == ["1080p"])
        #expect(info.streams.first?.referer == "https://123moviesfree.club/")
        let calls = web.calls
        #expect(calls.count == 2)
        #expect(calls[0].url.contains("/wefeed-h5api-bff/detail?subjectId=9048868765454191080"))
        #expect(calls[1].url.contains("detailPath=dune-slug"))
        #expect(calls[0].headers.first { $0.0.lowercased() == "x-fetch-thief" }?.1 == Data(Array("everyday".utf8) + [0xA0]))
        #expect(calls[1].headers.first { $0.0.lowercased() == "referer" }?.1 == Data("https://123moviesfree.club/detail/dune-slug".utf8))
        #expect(calls[1].headers.first { $0.0.lowercased() == "x-fetc-url" }?.1 == Data(Array("h5sec".utf8) + [0xA0]))
        #expect(calls[1].headers.first { $0.0.lowercased() == "x-fetch-thief" }?.1 == Data(Array("everyday".utf8) + [0xA0]))
    }

    // MARK: - UGC collection matcher

    private let ugcCollection = #"""
    {"code":0,"data":{"items":[
    {"epTitle":"S1EP10","title":"Dune S1E10","resources":[{"url":"https://cdn.test/ugc-e10.mp4","resolutions":"1080","size":"10","duration":5700,"signCookie":""}]},
    {"epTitle":"S1EP2","title":"Dune S1E2","resources":[{"url":"https://cdn.test/ugc-e2.mp4","resolutions":"1080","size":"2","duration":5900,"signCookie":""}]},
    {"epTitle":"S1EP1","title":"Dune S1E1","resources":[{"url":"https://cdn.test/ugc-e1.mp4","resolutions":"1080","size":"1","duration":5750,"signCookie":""}]},
    {"epTitle":"S1EP20","title":"Dune S1E20","resources":[{"url":"https://cdn.test/ugc-e20.mp4","resolutions":"1080","size":"20","duration":5900,"signCookie":""}]}
    ]}}
    """#

    private func stubUGCCollection(_ collection: String, videoID: String? = nil) {
        stubEmptyPlayInfo()
        let first = videoID.map {
            #"{"code":0,"data":{"ugcVideoId":"\#($0)","belongToCollection":{"collectionId":"c1"}}}"#
        } ?? #"{"code":0,"data":{"belongToCollection":{"collectionId":"c1"}}}"#
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/ugc/video/first-by-subject",
            .json(first)
        )
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/ugc/collection/download-list",
            .json(collection)
        )
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/subject-api/resource",
            .json(emptyResources)
        )
    }

    @Test("UGC markers do not match a longer episode number")
    func ugcMarkerBoundaries() {
        #expect(MovieBoxCatalogRepository.ugcMarkerRank(
            epTitle: "S1EP10",
            title: "Dune S1E10",
            season: 1,
            episode: 1
        ) == 0)
        #expect(MovieBoxCatalogRepository.ugcMarkerRank(
            epTitle: "S1EP20",
            title: "Dune S1E20",
            season: 1,
            episode: 2
        ) == 0)
        #expect(MovieBoxCatalogRepository.ugcMarkerRank(
            epTitle: "S1EP2",
            title: "Dune S1E2",
            season: 1,
            episode: 2
        ) == 2)
        #expect(MovieBoxCatalogRepository.ugcMarkerRank(
            epTitle: nil,
            title: "Dune S1E2",
            season: 1,
            episode: 2
        ) == 1)
        // A conflicting title cannot override an epTitle that names a different
        // episode.
        #expect(MovieBoxCatalogRepository.ugcMarkerRank(
            epTitle: "S1EP10",
            title: "Dune S1E2",
            season: 1,
            episode: 2
        ) == 0)
        #expect(MovieBoxCatalogRepository.ugcHasEpisodeMarker(
            epTitle: "S1EP10",
            title: nil
        ))
        #expect(MovieBoxCatalogRepository.ugcHasEpisodeMarker(
            epTitle: nil,
            title: "Dune"
        ) == false)
    }

    @Test("UGC episode 1 skips S1EP10 and plays S1EP1")
    func ugcEpisodeOneSkipsTen() async throws {
        MovieBoxStubURLProtocol.reset()
        stubUGCCollection(ugcCollection)

        let info = try await repository().playInfo(
            subjectID: "ugc-series-one",
            season: 1,
            episode: 1
        )

        #expect(info.streams.map(\.url) == ["https://cdn.test/ugc-e1.mp4"])
    }

    @Test("UGC episode 2 picks the exact S1EP2 item, not S1EP20")
    func ugcEpisodeTwoExactMatch() async throws {
        MovieBoxStubURLProtocol.reset()
        stubUGCCollection(ugcCollection)

        let info = try await repository().playInfo(
            subjectID: "ugc-series-two",
            season: 1,
            episode: 2
        )

        #expect(info.streams.map(\.url) == ["https://cdn.test/ugc-e2.mp4"])
    }

    @Test("a marked UGC collection with no matching episode never plays episode 1")
    func ugcMismatchDoesNotFallBackToFirstItem() async {
        MovieBoxStubURLProtocol.reset()
        stubUGCCollection(
            #"""
            {"code":0,"data":{"items":[
            {"epTitle":"S1EP1","title":"Dune S1E1","resources":[{"url":"https://cdn.test/ugc-video-e1.mp4","resolutions":"1080","size":"1","duration":5750,"signCookie":""}]}
            ]}}
            """#,
            videoID: "episode-one-video"
        )
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/ugc/video/download",
            .json(#"""
            {"code":0,"data":{"items":[
            {"resources":[{"url":"https://cdn.test/ugc-video-e1.mp4","resolutions":"1080","size":"1","duration":5750,"signCookie":""}]}
            ]}}
            """#)
        )

        do {
            _ = try await repository().playInfo(
                subjectID: "ugc-series-three",
                season: 1,
                episode: 2
            )
            Issue.record("expected no source for a mismatched episode, got success")
        } catch {
            if case .upstream = error {} else {
                Issue.record("expected .upstream, got \(error)")
            }
        }
    }

    @Test("an unlabelled collection keeps episode 1's first-item fallback")
    func ugcUnlabelledEpisodeOneFallback() async throws {
        MovieBoxStubURLProtocol.reset()
        stubUGCCollection(#"""
        {"code":0,"data":{"items":[
        {"title":"Dune","resources":[{"url":"https://cdn.test/ugc-unlabelled.mp4","resolutions":"1080","size":"1","duration":5750,"signCookie":""}]}
        ]}}
        """#)

        let info = try await repository().playInfo(
            subjectID: "ugc-series-four",
            season: 1,
            episode: 1
        )

        #expect(info.streams.map(\.url) == ["https://cdn.test/ugc-unlabelled.mp4"])
    }

    /// The live collection is ordered by episode and longer than one page
    /// (One Piece: 1155 items under `S1EPn`). Reading page one only made every
    /// episode past the fiftieth resolve to "no playback source".
    private func stubPagedUGC(page2EpTitle: String = "S1EP51") {
        stubEmptyPlayInfo()
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/ugc/video/first-by-subject",
            .json(#"{"code":0,"data":{"belongToCollection":{"collectionId":"c1"}}}"#)
        )
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/ugc/collection/download-list",
            page: 1,
            .json(#"""
            {"code":0,"data":{"pager":{"hasMore":true},"items":[
            {"epTitle":"S1EP1","title":"Pilot","resources":[{"url":"https://cdn.test/ugc-page1-e1.mp4","resolutions":"1080","size":"1","duration":100,"signCookie":""}]},
            {"epTitle":"S1EP2","title":"The Talk","resources":[{"url":"https://cdn.test/ugc-page1-e2.mp4","resolutions":"1080","size":"1","duration":100,"signCookie":""}]}
            ]}}
            """#)
        )
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/ugc/collection/download-list",
            page: 2,
            .json(#"""
            {"code":0,"data":{"pager":{"hasMore":false},"items":[
            {"epTitle":"\#(page2EpTitle)","title":"Later","resources":[{"url":"https://cdn.test/ugc-page2.mp4","resolutions":"1080","size":"2","duration":100,"signCookie":""}]}
            ]}}
            """#)
        )
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/subject-api/resource",
            .json(emptyResources)
        )
    }

    @Test("a collection episode past page one still resolves")
    func ugcCollectionPagesBeyondTheFirstPage() async throws {
        MovieBoxStubURLProtocol.reset()
        stubPagedUGC()

        let info = try await repository().playInfo(
            subjectID: "ugc-series-five",
            season: 1,
            episode: 51
        )

        #expect(info.streams.map(\.url) == ["https://cdn.test/ugc-page2.mp4"])
        #expect(MovieBoxStubURLProtocol.requests().contains { $0.contains("page=2") })
    }

    /// Without the pager, season five's exact marker was never read: a bare
    /// `E1` on page one (season one) answered first and played episode one.
    @Test("an exact season marker on a later page outranks an early bare one")
    func ugcExactSeasonMarkerOutranksEarlyBareMarker() async throws {
        MovieBoxStubURLProtocol.reset()
        stubPagedUGC(page2EpTitle: "S5EP2")

        let info = try await repository().playInfo(
            subjectID: "ugc-series-six",
            season: 5,
            episode: 2
        )

        #expect(info.streams.map(\.url) == ["https://cdn.test/ugc-page2.mp4"])
    }

    /// The live cluster rejects `perPage` above 20 with HTTP 400. Asking for 50
    /// emptied the resource rung, the duration scan and the per-episode caption
    /// id without any error the caller could see.
    @Test("the resource listing asks for the page size the gateway accepts")
    func resourceListingUsesAcceptedPageSize() async throws {
        MovieBoxStubURLProtocol.reset()
        stubEmptyPlayInfo()
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/subject-api/resource",
            .json(#"""
            {"code":0,"data":{"pager":{"hasMore":false},"list":[
            {"se":1,"ep":1,"duration":100,"resolution":1080,"size":"1","resourceId":"r1","resourceLink":"https://cdn.test/res-e1.mp4"}
            ]}}
            """#)
        )

        let info = try await repository().playInfo(
            subjectID: "series-seven",
            season: 1,
            episode: 1
        )

        #expect(info.streams.map(\.url) == ["https://cdn.test/res-e1.mp4"])
        let calls = MovieBoxStubURLProtocol.requests().filter {
            $0.contains("subject-api/resource")
        }
        #expect(!calls.isEmpty)
        #expect(calls.allSatisfy { $0.contains("perPage=20") })
    }

    private func stubDetail(resourceId: String = "res-1") {
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/subject-api/get",
            .json("""
            {"code":0,"data":{"subjectId":"title-1","title":"Dune",
            "resourceDetectors":[{"resourceId":"\(resourceId)"}]}}
            """)
        )
    }

    private func stubCaptions(_ body: String) {
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/subject-api/get-ext-captions",
            .json(body)
        )
    }

    /// The live gateway emits `//cacdn…` on some hosts. Without a scheme the
    /// player cannot fetch the track, so the caption silently never appears —
    /// the "subtitles are broken" case that is not a missing subtitle at all.
    @Test("a protocol-relative caption URL is promoted to https")
    func protocolRelativeCaption() async throws {
        MovieBoxStubURLProtocol.reset()
        stubDetail()
        stubCaptions(#"""
        {"code":0,"data":{"extCaptions":[
        {"lan":"en","lanName":"English","url":"//cacdn.test/en.srt"}
        ]}}
        """#)

        let tracks = try await repository().subtitleTracks(subjectID: "title-1")

        #expect(tracks.count == 1)
        #expect(tracks.first?.url == "https://cacdn.test/en.srt")
        #expect(tracks.first?.language == "English")
        #expect(tracks.first?.provider == .provider)
    }

    @Test("an absolute caption URL is left alone")
    func absoluteCaption() async throws {
        MovieBoxStubURLProtocol.reset()
        stubDetail()
        stubCaptions(#"""
        {"code":0,"data":{"extCaptions":[
        {"lan":"en","lanName":"English","url":"https://cacdn.test/en.vtt"}
        ]}}
        """#)

        let tracks = try await repository().subtitleTracks(subjectID: "title-1")

        #expect(tracks.first?.url == "https://cacdn.test/en.vtt")
        #expect(tracks.first?.format == "vtt")
    }

    @Test("a query string hides the extension, so the track is treated as SRT")
    func signedCaptionWithoutExtension() async throws {
        MovieBoxStubURLProtocol.reset()
        stubDetail()
        stubCaptions(#"""
        {"code":0,"data":{"extCaptions":[
        {"lan":"en","lanName":"English","url":"https://cacdn.test/sub?Policy=abc&Signature=def"}
        ]}}
        """#)

        let tracks = try await repository().subtitleTracks(subjectID: "title-1")

        // The converter also accepts an already-WebVTT body, so defaulting to
        // SRT is safe; feeding a signed SRT to the VTT parser raw is not.
        #expect(tracks.first?.format == "srt")
    }

    @Test("a caption with no usable URL is dropped, not emitted broken")
    func unusableCaptionIsDropped() async throws {
        MovieBoxStubURLProtocol.reset()
        stubDetail()
        stubCaptions(#"""
        {"code":0,"data":{"extCaptions":[
        {"lan":"en","lanName":"English"},
        {"lan":"fr","lanName":"French","url":""},
        {"lan":"hi","lanName":"Hindi","url":"https://cacdn.test/hi.srt"}
        ]}}
        """#)

        let tracks = try await repository().subtitleTracks(subjectID: "title-1")

        #expect(tracks.map(\.language) == ["Hindi"])
    }

    @Test("the language name wins over the bare code")
    func languageNamePreferred() async throws {
        MovieBoxStubURLProtocol.reset()
        stubDetail()
        stubCaptions(#"""
        {"code":0,"data":{"extCaptions":[
        {"lan":"en","lanName":"English (US)","url":"https://cacdn.test/en.srt"}
        ]}}
        """#)

        let tracks = try await repository().subtitleTracks(subjectID: "title-1")

        #expect(tracks.first?.language == "English (US)")
    }

    /// The endpoint is keyed on a resource id, and the title payload only names
    /// the title's first upload — season one, episode one for a series. Asking
    /// with that id answered every episode with episode one's file, so episode
    /// three showed subtitles that did not match its picture.
    @Test("captions are asked for by the playing episode's own resource id")
    func captionsUseEpisodeResource() async throws {
        MovieBoxStubURLProtocol.reset()
        stubDetail(resourceId: "res-s1e1")
        MovieBoxStubURLProtocol.stub(
            "/wefeed-mobile-bff/subject-api/resource",
            .json(#"""
            {"code":0,"data":{"list":[
            {"se":1,"ep":1,"duration":100,"resolution":1080,"resourceId":"res-s1e1","resourceLink":"https://cdn.test/e1.mp4"},
            {"se":1,"ep":3,"duration":100,"resolution":1080,"resourceId":"res-s1e3","resourceLink":"https://cdn.test/e3.mp4"}
            ],"pager":{"hasMore":false}}}
            """#)
        )
        stubCaptions(#"""
        {"code":0,"data":{"extCaptions":[
        {"lan":"en","lanName":"English","url":"https://cacdn.test/e3.srt"}
        ]}}
        """#)

        _ = try await repository().subtitleTracks(subjectID: "title-1", season: 1, episode: 3)

        let captionCall = try #require(
            MovieBoxStubURLProtocol.requests().last { $0.contains("get-ext-captions") }
        )
        #expect(captionCall.contains("resourceId=res-s1e3"))
        #expect(!captionCall.contains("resourceId=res-s1e1"))
    }

    /// A film has no episode listing to narrow, so the title's own detector is
    /// still the only id there is.
    @Test("a film still uses the title's detector")
    func captionsUseTitleDetectorForFilm() async throws {
        MovieBoxStubURLProtocol.reset()
        stubDetail(resourceId: "res-film")
        stubCaptions(#"""
        {"code":0,"data":{"extCaptions":[
        {"lan":"en","lanName":"English","url":"https://cacdn.test/film.srt"}
        ]}}
        """#)

        let tracks = try await repository().subtitleTracks(subjectID: "title-1")

        #expect(tracks.count == 1)
        let captionCall = try #require(
            MovieBoxStubURLProtocol.requests().last { $0.contains("get-ext-captions") }
        )
        #expect(captionCall.contains("resourceId=res-film"))
    }
}
