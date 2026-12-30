import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A resolved direct file URL and the referer its host expects. The URL is
/// bound to this device and expires, so it is never stored across launches.
public struct ResolvedResource: Sendable, Equatable {
    public let url: URL
    public let referer: String

    public init(url: URL, referer: String) {
        self.url = url
        self.referer = referer
    }
}

/// Why a download gate could not be resolved, in user-facing words.
public struct ResourceGateError: Error, LocalizedError, Sendable {
    public let message: String

    public init(_ message: String) { self.message = message }

    public var errorDescription: String? { message }
}

/// Resolves a DownloadWella gate page on the device: GET the page, read its
/// download form, POST it, and read the direct link from the answer. No web
/// view and no ad script is involved; the direct link is never sent to the
/// gateway because it is bound to this device's IP.
public struct ResourceGateResolver: Sendable {
    private let session: URLSession
    private let userAgent = "Mozilla/5.0"

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func resolve(gateURL: URL) async throws -> ResolvedResource {
        var get = URLRequest(url: gateURL, timeoutInterval: 25)
        get.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        get.setValue(Self.origin(of: gateURL) + "/", forHTTPHeaderField: "Referer")
        let pageData: Data
        let pageResponse: URLResponse
        do {
            (pageData, pageResponse) = try await session.data(for: get)
        } catch {
            throw ResourceGateError("The download page is not reachable right now.")
        }
        guard let http = pageResponse as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ResourceGateError("The download page refused the request.")
        }
        let page = String(decoding: pageData, as: UTF8.self)
        guard let fields = Self.gateForm(from: page) else {
            throw ResourceGateError("The download page has changed. Try again later.")
        }

        let referer = fields["referer"].flatMap { $0.isEmpty ? nil : $0 }
            ?? (Self.origin(of: gateURL) + "/")
        var post = URLRequest(url: gateURL, timeoutInterval: 25)
        post.httpMethod = "POST"
        post.httpBody = Data(Self.formBody(fields).utf8)
        post.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        post.setValue(referer, forHTTPHeaderField: "Referer")
        post.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        if let cookie = Self.cookieHeader(from: http, url: gateURL) {
            post.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        let bodyData: Data
        let bodyResponse: URLResponse
        do {
            (bodyData, bodyResponse) = try await session.data(for: post)
        } catch {
            throw ResourceGateError("The download page did not answer. Try again.")
        }
        guard let bodyHTTP = bodyResponse as? HTTPURLResponse, (200..<300).contains(bodyHTTP.statusCode) else {
            throw ResourceGateError("The download page refused the request.")
        }
        let body = String(decoding: bodyData, as: UTF8.self)
        guard let url = Self.directLink(from: body) else {
            throw ResourceGateError("The direct download link is not available. Try again later.")
        }
        return ResolvedResource(url: url, referer: gateURL.absoluteString)
    }

    // MARK: - Parsing (shared vectors in contracts/resource-gate-vectors.json)

    /// Reads the DownloadWella download form fields from a gate page.
    public static func gateForm(from html: String) -> [String: String]? {
        guard let tag = regex("<form\\b[^>]*\\bname\\s*=\\s*[\"']F1[\"'][^>]*>", in: html).first,
              let tagRange = Range(tag.range, in: html) else {
            return nil
        }
        let rest = html[tagRange.upperBound...]
        let body: Substring
        if let end = rest.range(of: "</form>", options: .caseInsensitive) {
            body = rest[..<end.lowerBound]
        } else {
            body = rest
        }
        var fields: [String: String] = [:]
        for input in regex("<input\\b[^>]*>", in: String(body)) {
            guard let inputRange = Range(input.range, in: String(body)) else { continue }
            let inputTag = String(String(body)[inputRange])
            let name = attribute("name", in: inputTag)
            guard !name.isEmpty else { continue }
            fields[name] = unescape(attribute("value", in: inputTag))
        }
        guard !(fields["op"] ?? "").isEmpty, !(fields["id"] ?? "").isEmpty else { return nil }
        return fields
    }

    /// Reads the direct file URL from the page the gate answers with. Only the
    /// download subdomain `/d/…` shape is accepted.
    public static func directLink(from html: String) -> URL? {
        for match in regex("<a\\b[^>]*\\bhref\\s*=\\s*\"([^\"]+)\"", in: html) {
            guard match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: html) else { continue }
            let raw = unescape(String(html[range]))
            guard let url = URL(string: raw), url.scheme == "https",
                  let host = url.host?.lowercased(), isDirectHost(host),
                  url.path.hasPrefix("/d/") else { continue }
            return url
        }
        return nil
    }

    // MARK: - Internals

    private static func isDirectHost(_ host: String) -> Bool {
        host.hasSuffix(".downloadwella.com") || host.hasSuffix(".wetafiles.com")
    }

    private static func formBody(_ fields: [String: String]) -> String {
        fields.map { "\(encode($0.key))=\(encode($0.value))" }
            .sorted()
            .joined(separator: "&")
    }

    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func origin(of url: URL) -> String {
        guard let scheme = url.scheme, let host = url.host else { return "https://downloadwella.com" }
        return "\(scheme)://\(host)"
    }

    private static func cookieHeader(from response: HTTPURLResponse, url: URL) -> String? {
        let headers = response.allHeaderFields.reduce(into: [String: String]()) { result, pair in
            if let key = pair.key as? String, let value = pair.value as? String {
                result[key] = value
            }
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: url)
        guard !cookies.isEmpty else { return nil }
        return cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    private static func regex(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let expression = try? NSRegularExpression(
            pattern: pattern,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else { return [] }
        return expression.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    private static func attribute(_ name: String, in tag: String) -> String {
        let pattern = "(?i)\\b\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')"
        guard let match = regex(pattern, in: tag).first else { return "" }
        for index in 1..<match.numberOfRanges {
            if let range = Range(match.range(at: index), in: tag) {
                return String(tag[range])
            }
        }
        return ""
    }

    private static func unescape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}
