import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Injects the raw-byte HTTP GET used by the H5 web endpoints; tests use it
/// to keep the web rung offline and deterministic.
public typealias RawHTTPGetter = @Sendable (
    _ url: String,
    _ headers: [(String, Data)],
    _ timeout: TimeInterval
) async throws -> (Int, Data)

/// The signed HTTP client for the MovieBox gateway: host failover, request
/// signing, the guest token, and a small GET cache.
///
/// A byte-faithful Swift port of `core/session/session.go` (Go), which is the
/// single source of truth; the signing layer both share is pinned by
/// `contracts/signing-vectors.json`. The app talks to MovieBox directly through
/// this client — no gateway server required.
public actor MovieBoxSession {

    /// The error surface of one session call.
    public enum SessionError: Error, Sendable {
        case noHosts
        case http(status: Int, body: String?)
        /// The wire never answered: DNS, no route, TLS, a timeout. Kept apart
        /// from `.http` because there is no status to report and the error's
        /// own description is a multi-line `NSError` dump — the failing URL,
        /// the CFStream codes and the task id — which must never become a
        /// message on screen.
        case transport(code: URLError.Code)
        case badResponse
    }

    // Identity mirrors the MovieBox/4.0.02 Android client the gateway filters
    // on; these are not cosmetic (Go session.Config defaults).
    public struct Identity: Sendable {
        var userAgent = "MovieBox/4.0.02 (Android 14; Pixel 6)"
        var appID = "4U01pxRu278GqCZKY9"
        var region: String
        var timezone: String
        var lang = "en"
        var os = "android"
        var appVersion = "4.0.02"
        var signVer = "2.0"

        init(region: String = "IN", timezone: String = "Asia/Kolkata") {
            self.region = region
            self.timezone = timezone
        }
        /// JSON for the `X-Client-Info` header. `device_id` is required for the
        /// guest bootstrap (verified live: 400 PARAMS_ERROR without it), and it
        /// must be a 32-hex Android id: an IMEI-shaped 15-digit id is answered
        /// 406 "find no content" by content endpoints (verified live).
        ///
        /// Built from the install's own id: one shared constant made every copy
        /// of the app look like the same device, and a filtered identity is
        /// answered 406 on some clusters.
        var clientInfo: String {
            #"{"device_id":"\#(DeviceIdentity.current)","device_type":"android","device_brand":"google","device_model":"Pixel 6","os_version":"14","app_version":"4.0.02","lang":"en","region":"\#(region)","timezone":"\#(timezone)"}"#
        }
    }

    private let hosts: [String]
    private let tvHosts: [String]
    private let timeout: TimeInterval
    private let session: URLSession
    private let rawHTTP: RawHTTPGetter?
    private let maxResponseBytes = 8 << 20
    private nonisolated let identity: Identity
    private nonisolated let tvIdentity: TVIdentity
    private let now: @Sendable () -> Int64

    private var hostIndex = 0
    private var token = ""
    private var tvHostIndex = 0
    private var tvToken = ""

    /// The TV BFF client identity (com.community.mbox.tv / 1.2.3.1113). It
    /// authenticates through `/wefeed-tv-bff/user/visitor-login` and returns
    /// real media resources where the mobile endpoint serves the update decoy.
    private struct TVIdentity: Sendable {
        let userAgent = "com.community.mbox.tv/50040022 (Linux; U; Android 14; en_US; TV; Build/UP1A.231005.007; Cronet/135.0.7012.3)"
        let appVersion = "1.2.3.1113"
        let clientInfo: String

        init(clientInfo: String) {
            self.clientInfo = clientInfo
        }
    }
    /// GET cache. The gateway is aggressively rate-limited, and rails are
    /// re-requested on every tab appearance.
    private var cache: [String: (expires: Date, data: Data)] = [:]
    private let cacheTTL: TimeInterval

    public init(
        hosts: [String],
        timeout: TimeInterval = 20,
        cacheTTL: TimeInterval = 300,
        session: URLSession? = nil,
        region: String = "IN",
        now: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) },
        rawHTTP: RawHTTPGetter? = nil,
        tvHosts: [String]? = nil
    ) {
        let resolved = ProviderRegion.resolve(region) ?? ProviderRegion.resolve("IN")!
        self.identity = Identity(region: resolved.code, timezone: resolved.timezone)
        self.hosts = hosts
        // A custom host pool (tests or a loopback gateway) serves the TV routes
        // too; production uses the TV host pool from Genga-World.
        self.tvHosts = tvHosts ?? (hosts == Self.defaultHosts ? Self.defaultTVHosts : hosts)
        let device = DeviceIdentity.current
        self.tvIdentity = TVIdentity(
            clientInfo: "{\"package_name\":\"com.community.mbox.tv\",\"version_name\":\"1.2.3.1113\",\"version_code\":50040022,\"os\":\"android\",\"os_version\":\"14\",\"install_ch\":\"ps\",\"device_id\":\"\(device)\",\"install_store\":\"ps\",\"gaid\":\"\",\"brand\":\"Google\",\"model\":\"TV\",\"system_language\":\"en\",\"net\":\"wifi\",\"region\":\"\(resolved.code)\",\"timezone\":\"\(resolved.timezone)\",\"sp_code\":\"404\"}"
        )
        self.timeout = timeout
        self.cacheTTL = cacheTTL
        self.session = session ?? URLSession(configuration: .ephemeral)
        self.now = now
        self.rawHTTP = rawHTTP
    }

    /// The validated region this session stamps on the header and client info.
    public nonisolated var regionCode: String { identity.region }

    /// The default host pool, matching the Go client's.
    public static let defaultHosts = [
        "api6.aoneroom.com",
        "api6sg.aoneroom.com",
        "api5.aoneroom.com",
        "api4.aoneroom.com",
        "api4sg.aoneroom.com",
        "api.aoneroom.com",
        "api.inmoviebox.com",
        "apig.inmoviebox.com",
    ]

    /// The TV BFF host pool; tv.aoneroom.com is primary and the mobile hosts
    /// keep the rung alive when the TV edge is down.
    public static let defaultTVHosts = [
        "tv.aoneroom.com",
        "api6.aoneroom.com",
        "api4sg.aoneroom.com",
        "api.inmoviebox.com",
    ]

    public init(
        timeout: TimeInterval = 20,
        cacheTTL: TimeInterval = 300,
        session: URLSession? = nil,
        region: String = "IN",
        rawHTTP: RawHTTPGetter? = nil
    ) {
        self.init(
            hosts: Self.defaultHosts,
            timeout: timeout,
            cacheTTL: cacheTTL,
            session: session,
            region: region,
            rawHTTP: rawHTTP
        )
    }

    public func currentToken() -> String { token }

    // MARK: - Public call surface

    /// Signs and sends one request, failing over across hosts on 403/429/5xx and
    /// re-bootstrapping the guest session on a missing/expired token (441/401).
    /// GET responses are cached for the configured TTL.
    public func call(
        _ method: String,
        _ path: String,
        body: String? = nil
    ) async throws(SessionError) -> Data {
        let cacheKey = method + " " + path
        if method == "GET", let hit = cache[cacheKey], hit.expires > Date() {
            return hit.data
        }
        guard !hosts.isEmpty else { throw .noHosts }

        var outcome = try await attempt(method, path, body)
        if outcome.status == 441 || outcome.status == 401 {
            // Content endpoints answer 441 until a guest bearer is presented:
            // drop any stale token, mint a fresh one, and replay once.
            token = ""
            if (try? await guestLogin()) != nil {
                outcome = try await attempt(method, path, body)
            }
        }
        if !(200..<300).contains(outcome.status) {
            throw .http(
                status: outcome.status,
                body: String(data: outcome.data.prefix(512), encoding: .utf8)
            )
        }
        if method == "GET" {
            cache[cacheKey] = (Date().addingTimeInterval(cacheTTL), outcome.data)
        }
        return outcome.data
    }

    /// Acquires an anonymous token (visitor-login). Idempotent.
    public func guestLogin() async throws(SessionError) -> String {
        if !token.isEmpty { return token }
        let data = try await attempt(POST, "/wefeed-mobile-bff/user-api/visitor-login", "{}").data
        struct Envelope: Decodable { struct D: Decodable { let token: String? }; let data: D? }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              let token = envelope.data?.token, !token.isEmpty
        else { throw .badResponse }
        self.token = token
        return token
    }

    // MARK: - Internals

    private struct Outcome {
        var status: Int
        var data: Data
    }

    private func attempt(_ method: String, _ path: String, _ body: String?) async throws(SessionError) -> Outcome {
        var lastError = SessionError.noHosts
        var lastStatus = 0

        for _ in hosts.indices {
            let base = currentBase()
            let rawURL = base + Self.withHost(path, host: Self.hostOf(base))
            let ts = now()
            let signed = Signing.headers(method: method, url: rawURL, body: body ?? "", tsMillis: ts)

            var request = URLRequest(url: URL(string: rawURL) ?? URL(fileURLWithPath: "/"))
            request.httpMethod = method
            request.timeoutInterval = timeout
            if let body, !body.isEmpty {
                request.httpBody = Data(body.utf8)
            }
            applyHeaders(to: &request, base: base, ts: ts, signed: signed)

            do {
                let (data, response) = try await session.data(for: request)
                let http = response as? HTTPURLResponse
                let status = http?.statusCode ?? -1
                // The gateway rotates the guest token via the x-user header.
                if let user = http?.value(forHTTPHeaderField: "x-user"),
                   let token = Self.tokenFromXUser(user) {
                    self.token = token
                }
                if (200..<300).contains(status) {
                    return Outcome(status: status, data: data)
                }
                // 441/401 are answered to `call` so it can login and replay;
                // every other status is handled here by failover or thrown.
                if status == 441 || status == 401 {
                    return Outcome(status: status, data: data)
                }
                lastStatus = status
                lastError = .http(status: status, body: String(data: data.prefix(512), encoding: .utf8))
                if Self.retryable(status) {
                    rotate()
                    continue
                }
                throw lastError
            } catch let error as SessionError {
                throw error
            } catch let error as URLError where error.code == .cancelled {
                // The caller went away; asking the next host the same question
                // would keep a dismissed screen's request alive.
                throw SessionError.transport(code: .cancelled)
            } catch let error as URLError {
                rotate()
                lastError = .transport(code: error.code)
                continue
            } catch {
                rotate()
                lastError = .transport(code: .unknown)
                continue
            }
        }
        _ = lastStatus
        throw lastError
    }

    private func applyHeaders(to request: inout URLRequest, base: String, ts: Int64, signed: Signing.SignedHeaders) {
        request.setValue(identity.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(signed.accept, forHTTPHeaderField: "Accept")
        request.setValue(signed.contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(signed.clientToken, forHTTPHeaderField: "X-Client-Token")
        request.setValue(signed.trSignature, forHTTPHeaderField: "x-tr-signature")
        request.setValue(identity.appVersion, forHTTPHeaderField: "X-M-Version")
        request.setValue(identity.signVer, forHTTPHeaderField: "X-Sign-Version")
        request.setValue("2", forHTTPHeaderField: "X-Play-Mode")
        request.setValue(String(ts), forHTTPHeaderField: "X-Timestamp")
        request.setValue("0", forHTTPHeaderField: "X-Client-Status")
        request.setValue(identity.appID, forHTTPHeaderField: "appid")
        request.setValue(identity.region, forHTTPHeaderField: "region")
        request.setValue(identity.lang, forHTTPHeaderField: "lang")
        request.setValue(identity.os, forHTTPHeaderField: "os")
        request.setValue(base + "/", forHTTPHeaderField: "Referer")
        request.setValue(identity.clientInfo, forHTTPHeaderField: "X-Client-Info")
        if !token.isEmpty {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
    }

    private func currentBase() -> String {
        let host = hosts[hostIndex]
        return host.contains("://") ? host : "https://" + host
    }

    private func rotate() {
        guard !hosts.isEmpty else { return }
        hostIndex = (hostIndex + 1) % hosts.count
    }

    // MARK: - TV BFF play

    /// Resolves full-length streams through the TV BFF play-info/v2 endpoint.
    ///
    /// The mobile play-info answers many titles with the 23-second update
    /// decoy while the TV app still lists the real media resources. The TV
    /// client has its own identity, host pool and visitor-login token
    /// (Genga-World LocalMovieBoxServer.kt:1745-1800).
    public func tvPlayStreams(
        subjectID: String,
        season: Int?,
        episode: Int?
    ) async -> [StreamRendition]? {
        guard !Task.isCancelled, !tvHosts.isEmpty else { return nil }
        let se = max(season ?? 0, 0)
        let ep = max(episode ?? 0, 0)
        let encodedID = Self.queryValueEncoded(subjectID)
        let path = "/wefeed-tv-bff/subject/play-info/v2?subjectId=\(encodedID)&se=\(se)&ep=\(ep)&vipLevel=1&isVip=true"
        do {
            if tvToken.isEmpty {
                _ = try await tvGuestLogin()
            }
            var outcome = try await tvAttempt("GET", path, nil)
            if outcome.status == 441 || outcome.status == 401 {
                tvToken = ""
                if (try? await tvGuestLogin()) != nil {
                    outcome = try await tvAttempt("GET", path, nil)
                }
            }
            guard (200..<300).contains(outcome.status) else { return nil }
            let streams = Self.decodeTVStreams(outcome.data, season: season, episode: episode)
            return streams.isEmpty ? nil : streams
        } catch {
            return nil
        }
    }

    private func tvGuestLogin() async throws(SessionError) -> String {
        if !tvToken.isEmpty { return tvToken }
        let outcome = try await tvAttempt("POST", "/wefeed-tv-bff/user/visitor-login", "{}")
        guard (200..<300).contains(outcome.status) else {
            throw .http(
                status: outcome.status,
                body: String(data: outcome.data.prefix(512), encoding: .utf8)
            )
        }
        struct Envelope: Decodable { struct D: Decodable { let token: String? }; let data: D? }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: outcome.data),
              let token = envelope.data?.token, !token.isEmpty
        else { throw .badResponse }
        self.tvToken = token
        return token
    }

    private func tvAttempt(
        _ method: String,
        _ path: String,
        _ body: String?
    ) async throws(SessionError) -> Outcome {
        var lastError = SessionError.noHosts
        var lastStatus = 0
        for _ in tvHosts.indices {
            let base = currentTVBase()
            let rawURL = base + Self.withHost(path, host: Self.hostOf(base))
            let ts = now()
            let signed = Signing.headers(method: method, url: rawURL, body: body ?? "", tsMillis: ts)

            var request = URLRequest(url: URL(string: rawURL) ?? URL(fileURLWithPath: "/"))
            request.httpMethod = method
            request.timeoutInterval = timeout
            if let body, !body.isEmpty {
                request.httpBody = Data(body.utf8)
            }
            applyTVHeaders(to: &request, base: base, ts: ts, signed: signed)

            do {
                let (data, response) = try await session.data(for: request)
                let http = response as? HTTPURLResponse
                let status = http?.statusCode ?? -1
                if let user = http?.value(forHTTPHeaderField: "x-user"),
                   let token = Self.tokenFromXUser(user) {
                    self.tvToken = token
                }
                if (200..<300).contains(status) {
                    return Outcome(status: status, data: data)
                }
                if status == 441 || status == 401 {
                    return Outcome(status: status, data: data)
                }
                lastStatus = status
                lastError = .http(status: status, body: String(data: data.prefix(512), encoding: .utf8))
                if Self.retryable(status) || status == 404 {
                    rotateTV()
                    continue
                }
                throw lastError
            } catch let error as SessionError {
                throw error
            } catch let error as URLError where error.code == .cancelled {
                throw SessionError.transport(code: .cancelled)
            } catch let error as URLError {
                rotateTV()
                lastError = .transport(code: error.code)
                continue
            } catch {
                rotateTV()
                lastError = .transport(code: .unknown)
                continue
            }
        }
        _ = lastStatus
        throw lastError
    }

    private func applyTVHeaders(
        to request: inout URLRequest,
        base: String,
        ts: Int64,
        signed: Signing.SignedHeaders
    ) {
        request.setValue(tvIdentity.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(signed.accept, forHTTPHeaderField: "Accept")
        request.setValue(signed.contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(signed.clientToken, forHTTPHeaderField: "X-Client-Token")
        request.setValue(signed.trSignature, forHTTPHeaderField: "x-tr-signature")
        request.setValue(tvIdentity.appVersion, forHTTPHeaderField: "X-M-Version")
        request.setValue(identity.signVer, forHTTPHeaderField: "X-Sign-Version")
        request.setValue("2", forHTTPHeaderField: "X-Play-Mode")
        request.setValue(String(ts), forHTTPHeaderField: "X-Timestamp")
        request.setValue("0", forHTTPHeaderField: "X-Client-Status")
        request.setValue(identity.appID, forHTTPHeaderField: "appid")
        request.setValue(identity.region, forHTTPHeaderField: "region")
        request.setValue(identity.lang, forHTTPHeaderField: "lang")
        request.setValue(identity.os, forHTTPHeaderField: "os")
        request.setValue(base + "/", forHTTPHeaderField: "Referer")
        request.setValue(tvIdentity.clientInfo, forHTTPHeaderField: "X-Client-Info")
        if !tvToken.isEmpty {
            request.setValue("Bearer " + tvToken, forHTTPHeaderField: "Authorization")
        }
    }

    private func currentTVBase() -> String {
        let host = tvHosts[tvHostIndex % tvHosts.count]
        return host.contains("://") ? host : "https://" + host
    }

    private func rotateTV() {
        guard !tvHosts.isEmpty else { return }
        tvHostIndex = (tvHostIndex + 1) % tvHosts.count
    }

    /// Parses TV play-info v2 resources/streams, dropping decoys and resources
    /// for a different episode.
    static func decodeTVStreams(_ data: Data, season: Int?, episode: Int?) -> [StreamRendition] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = root["data"] as? [String: Any]
        else { return [] }
        let requestedSeason = max(season ?? 0, 0)
        let requestedEpisode = max(episode ?? 0, 0)
        var out: [StreamRendition] = []
        var seen = Set<String>()

        if let resources = payload["resources"] as? [[String: Any]] {
            for item in resources {
                if requestedSeason > 0, let se = intValue(item["se"]), se > 0, se != requestedSeason { continue }
                if requestedEpisode > 0, let ep = intValue(item["ep"]), ep > 0, ep != requestedEpisode { continue }
                let raw = (item["url"] as? String) ?? (item["resourceLink"] as? String) ?? ""
                guard StreamRecovery.isUsable(raw) else { continue }
                let cookie = stringValue(item["signCookie"])
                let target = cookie.flatMap { StreamRecovery.manifest(fromSignCookie: $0) } ?? raw
                guard StreamRecovery.isUsable(target) else { continue }
                let resRaw = stringValue(item["resolution"])
                    ?? stringValue(item["resolutions"])?.split(separator: ",").first.map(String.init)
                    ?? ""
                let quality = tvQuality(resRaw)
                let codec = stringValue(item["codec"]) ?? stringValue(item["codecName"])
                let size = stringValue(item["size"]) ?? stringValue(item["fileSize"])
                guard seen.insert(quality + "\u{0}" + target).inserted else { continue }
                out.append(StreamRendition(
                    quality: quality,
                    url: target,
                    size: size,
                    cookie: cookie,
                    codec: codec,
                    referer: nil
                ))
            }
        }

        if let streams = payload["streams"] as? [[String: Any]] {
            for item in streams {
                guard let raw = item["url"] as? String, StreamRecovery.isUsable(raw) else { continue }
                let cookie = stringValue(item["signCookie"])
                let target = cookie.flatMap { StreamRecovery.manifest(fromSignCookie: $0) } ?? raw
                guard StreamRecovery.isUsable(target) else { continue }
                let resolutions = stringValue(item["resolutions"]) ?? stringValue(item["resolution"]) ?? ""
                let labels = resolutions
                    .split(separator: ",")
                    .map { tvQuality(String($0)) }
                    .filter { !$0.isEmpty && $0 != "Auto" }
                let qualities = labels.isEmpty ? ["Auto"] : labels
                let size = stringValue(item["size"])
                let codec = stringValue(item["codecName"])
                for quality in qualities {
                    guard seen.insert(quality + "\u{0}" + target).inserted else { continue }
                    out.append(StreamRendition(
                        quality: quality,
                        url: target,
                        size: size,
                        cookie: cookie,
                        codec: codec,
                        referer: nil
                    ))
                }
            }
        }

        return out.sorted {
            StreamRecovery.resolutionRank($0.quality) > StreamRecovery.resolutionRank($1.quality)
        }
    }

    private static func tvQuality(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Auto" }
        if trimmed.allSatisfy({ $0.isNumber }) { return trimmed + "p" }
        return trimmed
    }

    // MARK: - H5 web play

    /// Resolves the title's web detail page slug for the H5 play endpoint.
    ///
    /// The native `/subject-api/get` payload now carries an empty `detailUrl`,
    /// so the H5 BFF detail endpoint is the authoritative lookup. The request
    /// goes through [RawHTTPClient] because the H5 identity headers end in raw
    /// byte `0xA0`, which URLSession re-encodes as UTF-8. Returns nil when
    /// every domain misses.
    public func webDetailPath(subjectID: String) async -> String? {
        let encodedID = Self.queryValueEncoded(subjectID)
        for domain in Self.webPlayDomains {
            guard !Task.isCancelled else { return nil }
            let url = domain + "/wefeed-h5api-bff/detail?subjectId=" + encodedID
            guard let response = try? await performWebGET(
                url: url,
                referer: Self.webRefererOrigin + "/"
            ), response.status == 200,
               let path = Self.parseWebDetailPath(response.body), !path.isEmpty
            else { continue }
            return path
        }
        return nil
    }

    /// Resolves streams through the web H5 play endpoint.
    ///
    /// Since 2026-12 the native `play-info` endpoint answers every guest
    /// identity with the 23-second "update your app" decoy, and the UGC and
    /// resource recovery rungs are empty too. The web domains still return the
    /// real signed MP4s when asked with the raw-byte `x-fetc-url` and
    /// `x-fetch-thief` headers and a detail-page referer carrying the slug; no
    /// bearer token is needed. `nil` means this rung produced nothing, so
    /// callers keep the native recovery ladder as the fallback.
    public func webPlayStreams(
        subjectID: String,
        season: Int?,
        episode: Int?,
        detailPath: String
    ) async -> [StreamRendition]? {
        guard !detailPath.isEmpty else { return nil }
        let se = max(season ?? 0, 0)
        let ep = max(episode ?? 0, 0)
        let encodedPath = Self.queryValueEncoded(detailPath)
        let encodedID = Self.queryValueEncoded(subjectID)
        let referer = Self.webRefererOrigin + "/detail/" + detailPath
        for domain in Self.webPlayDomains {
            guard !Task.isCancelled else { return nil }
            let url = domain + "/wefeed-h5api-bff/subject/play?subjectId=\(encodedID)&se=\(se)&ep=\(ep)&detailPath=\(encodedPath)&streamSignType=1&supportCodecs%5Bhevc%5D=1&supportCodecs%5Bh264%5D=1"
            guard let response = try? await performWebGET(url: url, referer: referer),
                  response.status == 200
            else { continue }
            let streams = Self.decodeWebStreams(response.body, referer: domain + "/")
            if !streams.isEmpty { return streams }
        }
        return nil
    }

    private func performWebGET(url: String, referer: String) async throws -> RawHTTPResponse {
        let headers = Self.webHeaders(referer: referer)
        if let rawHTTP {
            let pairs = headers.map { ($0.name, Data($0.value)) }
            let (status, body) = try await rawHTTP(url, pairs, 12)
            return RawHTTPResponse(status: status, headers: [:], body: body)
        }
        return try await RawHTTPClient.get(url: url, headers: headers, timeout: 12)
    }

    private static func webHeaders(referer: String) -> [RawHTTPHeader] {
        [
            .text("User-Agent", webUserAgent),
            .text("Accept", "application/json"),
            .text("Accept-Encoding", "identity"),
            .text("Connection", "close"),
            .text("Referer", referer),
            .text("X-Client-Info", #"{"timezone":"Asia/Calcutta"}"#),
            .text("X-Request-Lang", "en"),
            RawHTTPHeader(name: "x-fetc-url", value: fetcURLValue),
            RawHTTPHeader(name: "x-fetch-thief", value: fetchThiefValue),
        ]
    }

    private static func queryValueEncoded(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    /// Reads the height from `1080` or `1920x1080`; the web API sends the former.
    static func webHeight(_ resolutions: String) -> Int {
        let tail = resolutions.split(whereSeparator: { $0 == "x" || $0 == "X" }).last.map(String.init)
            ?? resolutions
        return tail.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.first ?? 0
    }

    static func parseWebDetailPath(_ data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = root["data"] as? [String: Any],
              let subject = payload["subject"] as? [String: Any],
              let path = subject["detailPath"] as? String
        else { return nil }
        return path.isEmpty ? nil : path
    }

    /// Parses the H5 play envelope, dropping decoys and short notice clips.
    static func decodeWebStreams(_ data: Data, referer: String) -> [StreamRendition] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = root["data"] as? [String: Any],
              let raw = payload["streams"] as? [[String: Any]]
        else { return [] }
        var out: [StreamRendition] = []
        var seen = Set<String>()
        for item in raw {
            guard let url = item["url"] as? String, StreamRecovery.isUsable(url) else { continue }
            if let duration = Self.intValue(item["duration"]), duration > 0, duration < 90 { continue }
            let resolutions = Self.stringValue(item["resolutions"]) ?? ""
            let height = Self.webHeight(resolutions)
            let quality = height > 0 ? "\(height)p" : "Auto"
            guard seen.insert(quality + "\u{0}" + url).inserted else { continue }
            out.append(StreamRendition(
                quality: quality,
                url: url,
                size: Self.stringValue(item["size"]),
                cookie: Self.stringValue(item["signCookie"]),
                codec: Self.stringValue(item["codecName"]),
                referer: referer
            ))
        }
        return out.sorted { StreamRecovery.resolutionRank($0.quality) > StreamRecovery.resolutionRank($1.quality) }
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let n = value as? Int { return n }
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String { return Int(s) }
        return nil
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let s = value as? String, !s.isEmpty { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return nil
    }

    static let webPlayDomains = [
        "https://h5-api.aoneroom.com",
        "https://movieboxhd.net",
        "https://movie-box.co",
        "https://movieboxonline.net",
        "https://netnaija.film",
        "https://123moviesfree.club",
    ]
    /// Referer/Origin pair the live H5 edge expects: `movieboxhd.net` is the
    /// page that minted these signed URLs; other referers answer 404.
    private static let webRefererOrigin = "https://movieboxhd.net"
    private static let webUserAgent = "Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/154.0.0.0 Mobile Safari/537.36"
    /// The H5 gateway checks the exact bytes `h5sec` + raw `0xA0` (not UTF-8).
    static let fetcURLValue: [UInt8] = Array("h5sec".utf8) + [0xA0]
    /// Required alongside `x-fetc-url`; without it play returns the 23 s decoy.
    static let fetchThiefValue: [UInt8] = Array("everyday".utf8) + [0xA0]

    // MARK: - Pure helpers (static so they are testable without the actor)

    /// The gateway's mandatory `host` query parameter, which is also covered by
    /// the request signature.
    static func withHost(_ path: String, host: String) -> String {
        guard !host.isEmpty,
              var components = URLComponents(string: path)
        else { return path }
        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "host", value: host))
        components.queryItems = items
        return components.url?.absoluteString ?? path
    }

    static func hostOf(_ base: String) -> String {
        guard let url = URL(string: base),
              let parsed = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = parsed.host
        else { return base }
        return parsed.port.map { "\(host):\($0)" } ?? host
    }

    static func tokenFromXUser(_ raw: String) -> String? {
        struct User: Decodable { let token: String? }
        guard let data = raw.data(using: .utf8),
              let user = try? JSONDecoder().decode(User.self, from: data),
              let token = user.token, !token.isEmpty
        else { return nil }
        return token
    }

    /// 406/407 belong here: one deployment answers 406 for an identity its
    /// siblings accept, and the next host is the answer to that.
    static func retryable(_ status: Int) -> Bool {
        status == 403 || status == 406 || status == 407 || status == 429 || status >= 500
    }

    private let POST = "POST"
    private let GET = "GET"
}
