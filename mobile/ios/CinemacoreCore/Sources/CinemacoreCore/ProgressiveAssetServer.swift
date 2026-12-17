import Foundation
import NIOCore
import NIOFoundationCompat
import NIOHTTP1
import NIOPosix

#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// A loopback-only HTTP/1.1 server for growing download files.
///
/// The public surface is intentionally small: the app registers an asset, asks
/// for its URL, and stops the server when it leaves the foreground. Range
/// parsing and response selection live behind this seam.
public actor ProgressiveAssetServer {
    private let store: ProgressiveAssetStore
    private let host: String
    private let waitTimeout: TimeInterval
    private var baseURL: URL?
    private var channel: Channel?
    private var group: MultiThreadedEventLoopGroup?
    private var threadPool: NIOThreadPool?
    private var fileIO: NonBlockingFileIO?
    private var token: String?
    /// An actor is re-entrant across `await`, so the `channel == nil` guard alone
    /// lets two concurrent callers bind two listeners. Sharing the in-flight
    /// bind keeps `start()` idempotent for both sequential and concurrent calls.
    private var startTask: Task<Void, Error>?

    public init(
        store: ProgressiveAssetStore,
        host: String = "127.0.0.1",
        waitTimeout: TimeInterval = 60
    ) {
        self.store = store
        self.host = host
        self.waitTimeout = waitTimeout
    }

    /// Binds an ephemeral loopback port. Calling it twice is a no-op.
    public func start() async throws {
        guard channel == nil else { return }
        if let startTask {
            try await startTask.value
            return
        }

        let task = Task { try await self.bind() }
        startTask = task
        defer { startTask = nil }
        try await task.value
    }

    private func bind() async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        // File bodies are read off the event loop: `sendfile` is refused by the
        // app sandbox (SIGSYS), and a plain blocking read of a growing file on
        // the loop would stall every other request. One thread is enough for a
        // single local player's sequential ranges.
        let threadPool = NIOThreadPool(numberOfThreads: 1)
        threadPool.start()
        let fileIO = NonBlockingFileIO(threadPool: threadPool)
        let token = UUID().uuidString.lowercased()
        let store = self.store
        let waitTimeout = self.waitTimeout

        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 16)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                channel.pipeline.configureHTTPServerPipeline().flatMap {
                    channel.pipeline.addHandler(ProgressiveAssetHTTPHandler(
                        store: store,
                        token: token,
                        fileIO: fileIO,
                        waitTimeout: waitTimeout
                    ))
                }
            }

        var bound: Channel?
        do {
            let channel = try await bootstrap.bind(host: host, port: 0).get()
            bound = channel
            guard let port = channel.localAddress?.port,
                  let baseURL = URL(string: "http://\(host):\(port)")
            else {
                throw CinemacoreError.upstream("The progressive asset server bound an address it cannot express as a URL.")
            }
            self.channel = channel
            self.group = group
            self.threadPool = threadPool
            self.fileIO = fileIO
            self.token = token
            self.baseURL = baseURL
        } catch {
            // A failed start must not leave the listener or its event loop behind.
            if let bound { try? await bound.close().get() }
            try? await group.shutdownGracefully()
            try? await threadPool.shutdownGracefully()
            throw error
        }
    }

    public func stop() async {
        let channel = self.channel
        let group = self.group
        let threadPool = self.threadPool

        // Clear first: a caller asking for a URL while shutdown awaits must see
        // the server as stopped, and the actor is re-entrant across the awaits.
        self.channel = nil
        self.group = nil
        self.threadPool = nil
        self.fileIO = nil
        self.token = nil
        self.baseURL = nil

        if let channel { try? await channel.close().get() }
        if let group { try? await group.shutdownGracefully() }
        // After the channel: a pending read holds the pool until it returns.
        if let threadPool { try? await threadPool.shutdownGracefully() }
    }

    /// The URL the player should hand to `AVURLAsset`. `nil` until the server
    /// has started or when the asset is not registered.
    public func url(for assetID: String) async -> URL? {
        guard let baseURL, let token else { return nil }
        guard await store.asset(assetID) != nil else { return nil }
        // `stop()` may have run while the store hop was in flight.
        guard self.baseURL == baseURL, self.token == token else { return nil }
        return baseURL
            .appendingPathComponent("asset", isDirectory: true)
            .appendingPathComponent(token, isDirectory: true)
            .appendingPathComponent(assetID)
    }
}

/// One request at a time per connection; NIO confines a handler to its channel's
/// event loop, so the mutable head slot needs no lock.
private final class ProgressiveAssetHTTPHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart

    private let store: ProgressiveAssetStore
    private let token: String
    private let fileIO: NonBlockingFileIO
    private let waitTimeout: TimeInterval
    private var pendingHead: HTTPRequestHead?
    /// Keeps pipelined responses in request order. The store call itself may
    /// finish out of order, but the writes are chained.
    private var lastWrite: EventLoopFuture<Void>?

    init(
        store: ProgressiveAssetStore,
        token: String,
        fileIO: NonBlockingFileIO,
        waitTimeout: TimeInterval
    ) {
        self.store = store
        self.token = token
        self.fileIO = fileIO
        self.waitTimeout = waitTimeout
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        switch unwrapInboundIn(data) {
        case .head(let head):
            pendingHead = head
        case .body:
            break
        case .end:
            guard let head = pendingHead else { return }
            pendingHead = nil

            let channel = context.channel
            let eventLoop = context.eventLoop
            let store = self.store
            let token = self.token
            let fileIO = self.fileIO
            let waitTimeout = self.waitTimeout
            let method = head.method.rawValue
            let uri = head.uri
            let rangeHeader = head.headers.first(name: "Range")

            let response = eventLoop.makeFutureWithTask {
                await Self.response(
                    store: store,
                    token: token,
                    method: method,
                    uri: uri,
                    rangeHeader: rangeHeader,
                    waitTimeout: waitTimeout
                )
            }
            let previous = lastWrite ?? eventLoop.makeSucceededVoidFuture()
            let write = previous
                .always { _ in }
                .flatMap { _ in response }
                .flatMap { response in
                    Self.write(response, to: channel, fileIO: fileIO)
                }
            lastWrite = write
        }
    }

    private static func response(
        store: ProgressiveAssetStore,
        token: String,
        method: String,
        uri: String,
        rangeHeader: String?,
        waitTimeout: TimeInterval
    ) async -> ProgressiveAssetResponse {
        guard method == "GET" || method == "HEAD" else {
            return ProgressiveAssetResponse(
                status: 405,
                headers: ["Allow": "GET, HEAD", "Content-Length": "0", "Cache-Control": "no-store"]
            )
        }
        guard let assetID = assetID(from: uri, token: token) else {
            return ProgressiveAssetResponse(
                status: 404,
                headers: ["Content-Length": "0", "Cache-Control": "no-store"]
            )
        }
        return await store.awaitingResponse(
            for: assetID,
            method: method,
            rangeHeader: rangeHeader,
            timeout: waitTimeout
        )
    }

    /// `/asset/<token>/<assetID>`; anything else is indistinguishable from a
    /// missing asset so a stale token cannot probe the registry.
    private static func assetID(from uri: String, token: String) -> String? {
        let path = uri.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
            .first.map(String.init) ?? uri
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 4,
              parts[0].isEmpty,
              parts[1] == "asset",
              parts[2] == Substring(token)
        else { return nil }
        let raw = String(parts[3])
        return raw.removingPercentEncoding ?? raw
    }

    private static func write(
        _ response: ProgressiveAssetResponse,
        to channel: Channel,
        fileIO: NonBlockingFileIO
    ) -> EventLoopFuture<Void> {
        var headers = HTTPHeaders()
        for (name, value) in response.headers {
            headers.add(name: name, value: value)
        }
        let httpStatus = HTTPResponseStatus(statusCode: response.status)
        let head = HTTPServerResponsePart.head(HTTPResponseHead(
            version: .http1_1,
            status: httpStatus,
            headers: headers
        ))

        switch response.body {
        case .empty:
            channel.write(head, promise: nil)
            return channel.writeAndFlush(HTTPServerResponsePart.end(nil))

        case .bytes(let data):
            var buffer = channel.allocator.buffer(capacity: data.count)
            buffer.writeBytes(data)
            channel.write(head, promise: nil)
            channel.write(HTTPServerResponsePart.body(.byteBuffer(buffer)), promise: nil)
            return channel.writeAndFlush(HTTPServerResponsePart.end(nil))

        case .file(let url, let range):
            // The store counted these bytes a moment ago, but the file grows
            // under it and a restart replaces it: open first and measure the
            // descriptor itself. A range that no longer exists is retryable,
            // never a crash or a short body under a full Content-Length.
            guard range.start >= 0, range.start <= range.end, range.end < Int64(Int.max),
                  let handle = openHandle(at: url)
            else {
                return write(retryResponse(), to: channel, fileIO: fileIO)
            }
            guard let size = fileSize(of: handle), size > range.end else {
                try? handle.close()
                return write(retryResponse(), to: channel, fileIO: fileIO)
            }
            channel.write(head, promise: nil)
            // Stream in chunks: the whole body is a film, so it must never be
            // held in memory, and each chunk is only read after the previous
            // one reached the socket.
            let reading = fileIO.readChunked(
                fileHandle: handle,
                fromOffset: range.start,
                byteCount: Int(range.length),
                allocator: channel.allocator,
                eventLoop: channel.eventLoop
            ) { chunk in
                channel.writeAndFlush(HTTPServerResponsePart.body(.byteBuffer(chunk)))
            }
            let finished = reading.flatMap {
                channel.writeAndFlush(HTTPServerResponsePart.end(nil))
            }
            finished.whenComplete { _ in try? handle.close() }
            return finished
        }
    }

    private static func openHandle(at url: URL) -> NIOFileHandle? {
        let descriptor = open(url.path, O_RDONLY)
        guard descriptor >= 0 else { return nil }
        return NIOFileHandle(_deprecatedTakingOwnershipOfDescriptor: descriptor)
    }

    /// The open descriptor's own length, not the path's: a replaced file would
    /// otherwise let the response promise bytes this handle cannot read.
    private static func fileSize(of handle: NIOFileHandle) -> Int64? {
        let size: Int64? = try? handle.withUnsafeFileDescriptor { descriptor in
            var info = stat()
            guard fstat(descriptor, &info) == 0 else { return -1 }
            return Int64(info.st_size)
        }
        guard let size, size >= 0 else { return nil }
        return size
    }

    private static func retryResponse() -> ProgressiveAssetResponse {
        ProgressiveAssetResponse(
            status: 503,
            headers: [
                "Content-Length": "0",
                "Cache-Control": "no-store",
                "Retry-After": "1",
            ]
        )
    }
}
