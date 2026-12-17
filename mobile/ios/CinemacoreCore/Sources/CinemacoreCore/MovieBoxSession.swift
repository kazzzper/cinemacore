import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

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
    private let timeout: TimeInterval
    private let session: URLSession
    private let maxResponseBytes = 8 << 20
    private nonisolated let identity: Identity
    private let now: @Sendable () -> Int64

    private var hostIndex = 0
    private var token = ""
    /// Token for the H5 web play domains. Their identity differs from the
    /// native app identity, so it cannot share the guest login above.
    private var webToken: String?
    private let webDeviceID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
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
        now: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
    ) {
        let resolved = ProviderRegion.resolve(region) ?? ProviderRegion.resolve("IN")!
        self.identity = Identity(region: resolved.code, timezone: resolved.timezone)
        self.hosts = hosts
        self.timeout = timeout
        self.cacheTTL = cacheTTL
        self.session = session ?? URLSession(configuration: .ephemeral)
        self.now = now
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

    public init(
        timeout: TimeInterval = 20,
        cacheTTL: TimeInterval = 300,
        session: URLSession? = nil,
        region: String = "IN"
    ) {
        self.init(
            hosts: Self.defaultHosts,
            timeout: timeout,
            cacheTTL: cacheTTL,
            session: session,
            region: region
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

    // MARK: - H5 web play

    /// Resolves streams through the web H5 play endpoint.
    ///
    /// Since 2026-12 the native `play-info` endpoint answers every guest
    /// identity with the 23-second "update your app" decoy, and the UGC and
    /// resource recovery rungs are empty too. The web domains still return the
    /// real signed MP4s, but only when asked with the current `mbox.in`
    /// identity, a bearer token from the bootstrap endpoint, and the detail
    /// page slug. `nil` means this rung produced nothing, so callers keep the
    /// native recovery ladder as the fallback.
    public func webPlayStreams(
        subjectID: String,
        season: Int?,
        episode: Int?,
        detailPath: String
    ) async -> [StreamRendition]? {
        guard !detailPath.isEmpty else { return nil }
        let se = max(season ?? 0, 0)
        let ep = max(episode ?? 0, 0)
        let encodedPath = detailPath.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? detailPath
        for domain in Self.webPlayDomains {
            guard !Task.isCancelled else { return nil }
            guard let token = await bootstrapWebToken(force: false) else { return nil }
            let url = domain + "/wefeed-h5api-bff/subject/play?subjectId=\(subjectID)&se=\(se)&ep=\(ep)&detailPath=\(encodedPath)&streamSignType=1&supportCodecs%5Bhevc%5D=1&supportCodecs%5Bh264%5D=1"
            var request = URLRequest(url: URL(string: url) ?? URL(fileURLWithPath: "/"))
            request.timeoutInterval = 12
            request.setValue(Self.webUserAgent, forHTTPHeaderField: "User-Agent")
            request.setValue(domain + "/movies/\(detailPath)?id=\(subjectID)&type=/movie/detail&detailSe=&detailEp=&lang=en", forHTTPHeaderField: "Referer")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue(#"{"timezone":"Asia/Calcutta"}"#, forHTTPHeaderField: "X-Client-Info")
            request.setValue("en", forHTTPHeaderField: "X-Request-Lang")
            request.setValue("0", forHTTPHeaderField: "X-Vip-Restrict")
            request.setValue("0", forHTTPHeaderField: "X-No-High-Risk-Restrict")
            request.setValue("moviebox", forHTTPHeaderField: "X-Source")
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            guard let (data, response) = try? await session.data(for: request) else { continue }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { continue }
            let streams = Self.decodeWebStreams(data, referer: domain + "/")
            if !streams.isEmpty { return streams }
        }
        return nil
    }

    private func bootstrapWebToken(force: Bool) async -> String? {
        if !force, let webToken, !webToken.isEmpty { return webToken }
        let url = "https://apig.inmoviebox.com/wefeed-mobile-bff/tab/ranking-list?categoryType=4516404531735022304&host=apig.inmoviebox.com&page=1&perPage=1&tabId=0"
        let ts = now()
        let signed = Signing.headers(method: "GET", url: url, tsMillis: ts)
        let stamp = "\(ts / 1000)\(String(format: "%03d", ts % 1000))000\(Int.random(in: 0..<1000))"
        let buildTag = stamp + "." + Signing.md5Hex(Self.webBuildCert + "oneroom" + stamp)
        let info = #"{"package_name":"com.community.mbox.in","version_name":"4.0.03.0920.03","version_code":50020130,"os":"android","os_version":"14","device_id":"\#(webDeviceID)","install_store":"official","gaid":"1b2212c1-dadf-43c3-a0c8-bd6ce48ae22d","brand":"Google","model":"Pixel 8","system_language":"en","net":"NETWORK_WIFI","region":"IN","timezone":"Asia/Calcutta","sp_code":"","X-Client-Build":"\#(buildTag)"}"#
        var request = URLRequest(url: URL(string: url) ?? URL(fileURLWithPath: "/"))
        request.timeoutInterval = 20
        request.setValue(Self.webNativeUserAgent, forHTTPHeaderField: "user-agent")
        request.setValue(signed.accept, forHTTPHeaderField: "accept")
        request.setValue(signed.contentType, forHTTPHeaderField: "content-type")
        request.setValue("keep-alive", forHTTPHeaderField: "connection")
        request.setValue(signed.clientToken, forHTTPHeaderField: "x-client-token")
        request.setValue(signed.trSignature, forHTTPHeaderField: "x-tr-signature")
        request.setValue(info, forHTTPHeaderField: "x-client-info")
        request.setValue("0", forHTTPHeaderField: "x-client-status")
        request.setValue(buildTag, forHTTPHeaderField: "x-client-build")
        request.setValue(String(ts), forHTTPHeaderField: "x-timestamp")
        request.setValue("4.0.03.0920.03", forHTTPHeaderField: "x-m-version")
        request.setValue("2.0", forHTTPHeaderField: "x-sign-version")
        request.setValue("2", forHTTPHeaderField: "x-play-mode")
        request.setValue("4U01pxRu278GqCZKY9", forHTTPHeaderField: "appid")
        request.setValue("IN", forHTTPHeaderField: "region")
        request.setValue("en", forHTTPHeaderField: "lang")
        request.setValue("android", forHTTPHeaderField: "os")
        request.setValue("https://apig.inmoviebox.com/", forHTTPHeaderField: "referer")
        guard let (_, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              let raw = http.value(forHTTPHeaderField: "x-user"),
              let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = object["token"] as? String,
              !token.isEmpty
        else { return nil }
        webToken = token
        return token
    }

    /// Parses the H5 play envelope, dropping decoys and short notice clips.
    private static func decodeWebStreams(_ data: Data, referer: String) -> [StreamRendition] {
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
            let height = resolutions.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.max() ?? 0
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

    private static let webPlayDomains = [
        "https://123moviesfree.club",
        "https://movie-box.co",
        "https://movieboxonline.net",
        "https://sflix.film",
        "https://h5-api.aoneroom.com",
        "https://netnaija.film",
        "https://movieboxhd.net",
    ]
    private static let webNativeUserAgent = "com.community.mbox.in/50020130 (Linux; U; Android 14; en_IN; Pixel 8; Build/UD1A.230803.041; Cronet/145.0.7582.0)"
    private static let webUserAgent = "Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/154.0.0.0 Mobile Safari/537.36"
    private static let webBuildCert = "03d4b741632d136bc23e2de4c6adcdb7712f1980b619c183221801730bbd0410"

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
