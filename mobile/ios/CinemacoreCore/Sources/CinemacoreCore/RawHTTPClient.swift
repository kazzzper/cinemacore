import Foundation
#if canImport(Network)
import Network
import Security
#endif

/// One HTTP header whose value stays as bytes. The H5 gateway requires
/// `x-fetc-url: h5sec` followed by the single raw byte `0xA0`; URLSession and
/// other text-header APIs encode U+00A0 as UTF-8 `C2 A0`, which the gateway
/// answers 403.
struct RawHTTPHeader: Sendable {
    let name: String
    let value: [UInt8]

    static func text(_ name: String, _ value: String) -> RawHTTPHeader {
        RawHTTPHeader(name: name, value: Array(value.utf8))
    }
}

struct RawHTTPResponse: Sendable {
    let status: Int
    let headers: [String: String]
    let body: Data

    func header(_ name: String) -> String? {
        headers[name.lowercased()]
    }
}

enum RawHTTPError: Error, Sendable {
    case invalidURL
    case unsupportedScheme(String)
    case transport(String)
    case timedOut
    case malformedResponse(String)
    case responseTooLarge
    case unsupportedTransport
}

/// Serializes a raw HTTP/1.1 GET and parses responses incrementally. Kept
/// separate from the socket transport so the wire bytes and parser are
/// testable on the Linux host.
enum RawHTTPRequestBuilder {
    struct Target: Sendable {
        let scheme: String
        let host: String
        let port: Int
        let target: String
        let hostHeader: String
    }

    static func build(url: String, headers: [RawHTTPHeader]) throws -> (Target, Data) {
        guard let components = URLComponents(string: url),
              let scheme = components.scheme?.lowercased(),
              let host = components.host,
              !host.isEmpty
        else { throw RawHTTPError.invalidURL }
        guard scheme == "http" || scheme == "https" else {
            throw RawHTTPError.unsupportedScheme(scheme)
        }
        let defaultPort = scheme == "https" ? 443 : 80
        let port = components.port ?? defaultPort
        var target = components.percentEncodedPath
        if target.isEmpty { target = "/" }
        if let query = components.percentEncodedQuery, !query.isEmpty {
            target += "?" + query
        }
        let hostHeader = port == defaultPort ? host : "\(host):\(port)"

        var bytes = Array("GET \(target) HTTP/1.1\r\nHost: \(hostHeader)\r\n".utf8)
        for header in headers {
            bytes.append(contentsOf: header.name.utf8)
            bytes.append(contentsOf: [0x3A, 0x20]) // ": "
            bytes.append(contentsOf: header.value)
            bytes.append(contentsOf: [0x0D, 0x0A])
        }
        bytes.append(contentsOf: [0x0D, 0x0A])
        return (
            Target(
                scheme: scheme,
                host: host,
                port: port,
                target: target,
                hostHeader: hostHeader
            ),
            Data(bytes)
        )
    }
}

enum RawHTTPResponseParser {
    static let maxResponseBytes = 8 << 20
    static let maxHeaderBytes = 256 * 1024

    /// Returns nil while the response is still incomplete, unless `eof` is true.
    static func parse(_ data: Data, eof: Bool) throws -> RawHTTPResponse? {
        let bytes = Array(data)
        guard let headerEnd = findHeaderEnd(bytes) else {
            if eof {
                throw RawHTTPError.malformedResponse(
                    bytes.isEmpty ? "empty response" : "incomplete response headers"
                )
            }
            if bytes.count > maxHeaderBytes {
                throw RawHTTPError.malformedResponse("response headers too large")
            }
            return nil
        }
        guard headerEnd <= maxHeaderBytes else {
            throw RawHTTPError.malformedResponse("response headers too large")
        }

        // Split the header block into lines without its trailing blank line.
        var lines: [[UInt8]] = []
        var start = 0
        var index = 0
        let bodyStart = headerEnd
        while index < bytes.count && index < bodyStart {
            if bytes[index] == 0x0A {
                var end = index
                if end > start && bytes[end - 1] == 0x0D { end -= 1 }
                lines.append(Array(bytes[start..<end]))
                start = index + 1
            }
            index += 1
        }
        guard let statusLine = lines.first else {
            throw RawHTTPError.malformedResponse("missing status line")
        }
        let statusText = String(decoding: statusLine, as: UTF8.self)
        let statusParts = statusText.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard statusParts.count >= 2, let status = Int(statusParts[1]) else {
            throw RawHTTPError.malformedResponse("malformed status line")
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: 0x3A) else { continue }
            let name = String(decoding: line[..<colon], as: UTF8.self)
                .trimmingCharacters(in: .whitespaces)
                .lowercased()
            let value = String(decoding: line[line.index(after: colon)...], as: UTF8.self)
                .trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { headers[name] = value }
        }

        let bodyBytes = Array(bytes[bodyStart...])
        let transferEncoding = headers["transfer-encoding"]?.lowercased() ?? ""
        let body: [UInt8]
        if transferEncoding.contains("chunked") {
            guard let decoded = try decodeChunked(bodyBytes, eof: eof) else { return nil }
            body = decoded
        } else if let rawLength = headers["content-length"] {
            guard let length = Int(rawLength.trimmingCharacters(in: .whitespaces)), length >= 0 else {
                throw RawHTTPError.malformedResponse("invalid Content-Length")
            }
            guard length <= maxResponseBytes else { throw RawHTTPError.responseTooLarge }
            if bodyBytes.count < length {
                if eof { throw RawHTTPError.malformedResponse("body ended early") }
                return nil
            }
            body = Array(bodyBytes[0..<length])
        } else {
            if !eof { return nil }
            guard bodyBytes.count <= maxResponseBytes else { throw RawHTTPError.responseTooLarge }
            body = bodyBytes
        }
        return RawHTTPResponse(status: status, headers: headers, body: Data(body))
    }

    private static func findHeaderEnd(_ bytes: [UInt8]) -> Int? {
        guard bytes.count >= 4 else { return nil }
        var index = 0
        while index + 3 < bytes.count {
            if bytes[index] == 0x0D, bytes[index + 1] == 0x0A,
               bytes[index + 2] == 0x0D, bytes[index + 3] == 0x0A {
                return index + 4
            }
            index += 1
        }
        return nil
    }

    private static func decodeChunked(_ bytes: [UInt8], eof: Bool) throws -> [UInt8]? {
        var out: [UInt8] = []
        var index = 0
        while true {
            guard let line = lineEnd(bytes, from: index) else {
                if eof { throw RawHTTPError.malformedResponse("chunked body ended early") }
                return nil
            }
            let sizeText = String(decoding: bytes[index..<line.contentEnd], as: UTF8.self)
                .split(separator: ";", maxSplits: 1, omittingEmptySubsequences: true)
                .first
                .map(String.init)?
                .trimmingCharacters(in: .whitespaces) ?? ""
            guard let size = Int(sizeText, radix: 16), size >= 0 else {
                throw RawHTTPError.malformedResponse("invalid chunk size")
            }
            index = line.next
            if size == 0 {
                while true {
                    let trailerStart = index
                    guard let trailer = lineEnd(bytes, from: index) else {
                        if eof { throw RawHTTPError.malformedResponse("chunked trailer ended early") }
                        return nil
                    }
                    index = trailer.next
                    if trailer.contentEnd == trailerStart { return out }
                }
            }
            guard out.count + size <= maxResponseBytes else {
                throw RawHTTPError.responseTooLarge
            }
            guard index + size + 2 <= bytes.count else {
                if eof { throw RawHTTPError.malformedResponse("chunk data ended early") }
                return nil
            }
            out.append(contentsOf: bytes[index..<(index + size)])
            if bytes[index + size] != 0x0D || bytes[index + size + 1] != 0x0A {
                throw RawHTTPError.malformedResponse("missing chunk terminator")
            }
            index += size + 2
        }
    }

    private static func lineEnd(
        _ bytes: [UInt8],
        from start: Int
    ) -> (contentEnd: Int, next: Int)? {
        var index = start
        while index < bytes.count {
            if bytes[index] == 0x0A {
                let contentEnd = (index > start && bytes[index - 1] == 0x0D) ? index - 1 : index
                return (contentEnd, index + 1)
            }
            index += 1
        }
        return nil
    }
}

enum RawHTTPClient {
    static func get(
        url: String,
        headers: [RawHTTPHeader],
        timeout: TimeInterval = 12
    ) async throws -> RawHTTPResponse {
        var currentURL = url
        var currentHeaders = headers
        for attempt in 0..<4 {
            let (target, request) = try RawHTTPRequestBuilder.build(url: currentURL, headers: currentHeaders)
            let response = try await send(request, target: target, timeout: timeout)
            let redirectStatuses = [301, 302, 303, 307, 308]
            if attempt < 3, redirectStatuses.contains(response.status),
               let location = response.header("location"), !location.isEmpty,
               let base = URL(string: currentURL),
               let next = URL(string: location, relativeTo: base)?.absoluteString {
                currentURL = next
                currentHeaders = currentHeaders.filter {
                    let name = $0.name.lowercased()
                    return name != "host" && name != "referer"
                }
                continue
            }
            return response
        }
        throw RawHTTPError.malformedResponse("too many redirects")
    }

    private static func send(
        _ request: Data,
        target: RawHTTPRequestBuilder.Target,
        timeout: TimeInterval
    ) async throws -> RawHTTPResponse {
        #if canImport(Network)
        return try await NetworkRawHTTPTransport.send(request, target: target, timeout: timeout)
        #else
        throw RawHTTPError.unsupportedTransport
        #endif
    }
}

#if canImport(Network)
/// Raw TLS/TCP exchange through Network.framework. `NWConnection` sends the
/// serialized bytes untouched, unlike URLSession's text header encoder.
private final class NetworkRawHTTPConnection: @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "cinemacore.raw-http")
    private let lock = NSLock()
    private var continuation: CheckedContinuation<RawHTTPResponse, Error>?
    private var buffer = Data()
    private var finished = false
    private var timeoutWork: DispatchWorkItem?

    init(connection: NWConnection) {
        self.connection = connection
    }

    func start(
        request: Data,
        timeout: TimeInterval,
        continuation: CheckedContinuation<RawHTTPResponse, Error>
    ) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.send(request)
            case .failed(let error):
                self.finish(.failure(RawHTTPError.transport(error.localizedDescription)))
            case .cancelled:
                self.finish(.failure(RawHTTPError.transport("cancelled")))
            default:
                break
            }
        }
        connection.start(queue: queue)

        let work = DispatchWorkItem { [weak self] in
            self?.finish(.failure(RawHTTPError.timedOut))
        }
        lock.lock()
        timeoutWork = work
        lock.unlock()
        queue.asyncAfter(deadline: .now() + timeout, execute: work)
    }

    func cancel() {
        finish(.failure(RawHTTPError.transport("cancelled")))
    }

    private func send(_ request: Data) {
        connection.send(content: request, completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            if let error {
                self.finish(.failure(RawHTTPError.transport(error.localizedDescription)))
                return
            }
            self.receive()
        })
    }

    private func receive() {
        connection.receive(
            minimumIncompleteLength: 1,
            maximumLength: 64 * 1024
        ) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            lock.lock()
            if let data, !data.isEmpty { buffer.append(data) }
            let snapshot = buffer
            let done = finished
            lock.unlock()
            if done { return }
            if let error {
                self.finish(.failure(RawHTTPError.transport(error.localizedDescription)))
                return
            }
            do {
                if let parsed = try RawHTTPResponseParser.parse(snapshot, eof: isComplete) {
                    self.finish(.success(parsed))
                    return
                }
                if isComplete {
                    self.finish(.failure(RawHTTPError.malformedResponse("closed before a complete response")))
                    return
                }
                self.receive()
            } catch {
                self.finish(.failure(error))
            }
        }
    }

    private func finish(_ result: Result<RawHTTPResponse, Error>) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        let pending = continuation
        continuation = nil
        let work = timeoutWork
        timeoutWork = nil
        lock.unlock()
        work?.cancel()
        connection.cancel()
        switch result {
        case .success(let response):
            pending?.resume(returning: response)
        case .failure(let error):
            pending?.resume(throwing: error)
        }
    }
}

private enum NetworkRawHTTPTransport {
    static func send(
        _ request: Data,
        target: RawHTTPRequestBuilder.Target,
        timeout: TimeInterval
    ) async throws -> RawHTTPResponse {
        let parameters: NWParameters
        if target.scheme == "https" {
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions, target.host)
            let tcp = NWProtocolTCP.Options()
            tcp.connectionTimeout = Int(timeout)
            parameters = NWParameters(tls: tls, tcp: tcp)
        } else {
            let tcp = NWProtocolTCP.Options()
            tcp.connectionTimeout = Int(timeout)
            parameters = NWParameters(tls: nil, tcp: tcp)
        }
        guard let port = NWEndpoint.Port(rawValue: UInt16(target.port)) else {
            throw RawHTTPError.invalidURL
        }
        let connection = NWConnection(
            host: NWEndpoint.Host(target.host),
            port: port,
            using: parameters
        )
        let runner = NetworkRawHTTPConnection(connection: connection)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                runner.start(request: request, timeout: timeout, continuation: continuation)
            }
        } onCancel: {
            runner.cancel()
        }
    }
}
#endif
