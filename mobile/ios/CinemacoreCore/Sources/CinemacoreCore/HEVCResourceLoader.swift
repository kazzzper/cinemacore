import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(AVFoundation)
import AVFoundation
#endif

/// The bytes of one remote MP4 with a patched `hev1` index.
///
/// The whole-file repair (`HEVCRewrite.repairedFile`) has to hold every byte in
/// memory and therefore refuses files above its cap, which is most of what the
/// provider serves. This slices the same patched index out of the original URL
/// on demand: only the requested range is fetched, so a 12 GB film costs no more
/// than the `moov` and the bytes the player actually reads.
///
/// The patch is four bytes inside `moov`; every other range is proxied
/// unchanged. On iOS the result is served through ``HEVCResourceLoader``.
public struct HEVCPatchStream: Sendable {
    /// Where the unpatched bytes come from.
    public struct Source: Sendable, Hashable {
        public let url: URL
        public let headers: [String: String]
        public let totalBytes: Int64

        public init(url: URL, headers: [String: String] = [:], totalBytes: Int64) {
            self.url = url
            self.headers = headers
            self.totalBytes = totalBytes
        }
    }

    private let source: Source
    private let moovRange: ByteRange
    private let patchedMoov: Data
    private let session: URLSession

    public init(
        source: Source,
        moovRange: ByteRange,
        patchedMoov: Data,
        session: URLSession = .shared
    ) {
        self.source = source
        self.moovRange = moovRange
        self.patchedMoov = patchedMoov
        self.session = session
    }

    /// Bytes `offset..<offset+length` of the repaired file.
    ///
    /// `length <= 0` means "to the end". Ranges that overlap the index are
    /// stitched from the patch and the origin, so a request that starts before
    /// `moov` and ends inside it is answered whole.
    public func data(offset: Int64, length: Int64) async -> Data? {
        guard offset >= 0, offset < source.totalBytes else { return nil }
        let end = length > 0
            ? min(offset + length - 1, source.totalBytes - 1)
            : source.totalBytes - 1
        guard end >= offset else { return nil }

        var out = Data()
        var cursor = offset

        if cursor < moovRange.start {
            let segmentEnd = min(end, moovRange.start - 1)
            guard let before = await fetch(ByteRange(start: cursor, end: segmentEnd)) else {
                return nil
            }
            out.append(before)
            cursor = segmentEnd + 1
        }

        if cursor <= moovRange.end, cursor <= end {
            let segmentEnd = min(end, moovRange.end)
            guard let slice = moovSlice(from: cursor, through: segmentEnd) else { return nil }
            out.append(slice)
            cursor = segmentEnd + 1
        }

        if cursor <= end {
            guard let after = await fetch(ByteRange(start: cursor, end: end)) else { return nil }
            out.append(after)
        }

        guard Int64(out.count) == end - offset + 1 else { return nil }
        return out
    }

    private func moovSlice(from start: Int64, through end: Int64) -> Data? {
        let offset = Int(start - moovRange.start)
        let length = Int(end - start + 1)
        guard offset >= 0, length > 0, offset + length <= patchedMoov.count else { return nil }
        let lower = patchedMoov.startIndex + offset
        return patchedMoov[lower..<(lower + length)]
    }

    private func fetch(_ range: ByteRange) async -> Data? {
        guard range.length > 0 else { return Data() }
        var request = URLRequest(url: source.url)
        request.httpMethod = "GET"
        request.timeoutInterval = 60
        for (field, value) in source.headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        request.setValue(range.headerValue, forHTTPHeaderField: "Range")

        guard let (payload, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse
        else { return nil }

        switch http.statusCode {
        case 206:
            // A short body means the origin lied about the range; handing it
            // back would desynchronise the player rather than fail loudly.
            guard Int64(payload.count) == range.length else { return nil }
            return payload
        case 200:
            // A server that ignored `Range` sent everything: slice our window.
            let start = Int(range.start)
            let end = Int(range.end) + 1
            guard start >= 0, end <= payload.count else { return nil }
            return payload.subdata(in: start..<end)
        default:
            return nil
        }
    }
}

#if canImport(AVFoundation)
/// Serves a patched remote MP4 to `AVURLAsset` without a loopback socket.
///
/// `AVAssetResourceLoader` asks the delegate for content information and then
/// for the byte ranges the media stack wants. The delegate answers from
/// ``HEVCPatchStream``, so the index AVFoundation sees is `hvc1` while the
/// media bytes are still the originals.
public final class HEVCResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    /// A scheme AVFoundation cannot open by itself, so every request is routed
    /// here. The original path and extension are kept: AVFoundation uses them
    /// to recognise the container.
    public static let scheme = "cinemacore-hevc"

    /// One open-ended read is answered in chunks this size, so a request "to
    /// the end" cannot pull a whole film into memory before the player gets
    /// its first byte.
    private static let chunkBytes: Int64 = 4 << 20

    private let stream: HEVCPatchStream
    private let totalBytes: Int64
    private let lock = NSLock()
    private var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]

    public init(stream: HEVCPatchStream, totalBytes: Int64) {
        self.stream = stream
        self.totalBytes = totalBytes
        super.init()
    }

    /// The URL an `AVURLAsset` should be built from. It addresses nothing on
    /// the network; the delegate answers for it.
    public static func assetURL(for remote: URL) -> URL {
        var components = URLComponents(url: remote, resolvingAgainstBaseURL: false)
        components?.scheme = scheme
        if let url = components?.url { return url }
        // A URL too malformed for components still has to produce a custom
        // scheme, or AVFoundation would try to fetch it and bypass the patch.
        return URL(string: "\(scheme)://stream/\(UUID().uuidString).mp4")!
    }

    public func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        if let info = loadingRequest.contentInformationRequest {
            info.contentType = AVFileType.mp4.rawValue
            info.contentLength = totalBytes
            info.isByteRangeAccessSupported = true
            loadingRequest.finishLoading()
            return true
        }

        guard let dataRequest = loadingRequest.dataRequest else {
            loadingRequest.finishLoading()
            return true
        }

        let box = RequestBox(loadingRequest)
        let offset = dataRequest.requestedOffset
        let toEnd = dataRequest.requestsAllDataToEndOfResource
        let length = toEnd ? Int64(-1) : Int64(dataRequest.requestedLength)
        let id = ObjectIdentifier(loadingRequest)

        let task = Task { [stream, totalBytes] in
            if toEnd {
                var cursor = offset
                while !box.request.isCancelled, cursor < totalBytes {
                    let chunk = min(Self.chunkBytes, totalBytes - cursor)
                    guard let data = await stream.data(offset: cursor, length: chunk) else {
                        Self.fail(box.request)
                        return
                    }
                    box.request.dataRequest?.respond(with: data)
                    cursor += Int64(data.count)
                }
                if !box.request.isCancelled { box.request.finishLoading() }
                return
            }

            let data = await stream.data(offset: offset, length: length)
            guard !box.request.isCancelled else { return }
            if let data {
                box.request.dataRequest?.respond(with: data)
                box.request.finishLoading()
            } else {
                Self.fail(box.request)
            }
        }

        lock.lock()
        tasks[id] = task
        lock.unlock()

        Task { [weak self] in
            _ = await task.value
            self?.forget(id)
        }
        return true
    }

    public func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForCancellation loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        let id = ObjectIdentifier(loadingRequest)
        lock.lock()
        let task = tasks.removeValue(forKey: id)
        lock.unlock()
        task?.cancel()
        return true
    }

    private func forget(_ id: ObjectIdentifier) {
        lock.lock()
        tasks[id] = nil
        lock.unlock()
    }

    private static func fail(_ request: AVAssetResourceLoadingRequest) {
        request.finishLoading(with: NSError(
            domain: "Cinemacore.HEVCResourceLoader",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "The repaired video range could not be read."]
        ))
    }
}

/// Carries the loading request into the task. The request is only touched from
/// the delegate queue or after an await back on it, and the box exists to make
/// that ownership explicit to the compiler.
private final class RequestBox: @unchecked Sendable {
    let request: AVAssetResourceLoadingRequest

    init(_ request: AVAssetResourceLoadingRequest) {
        self.request = request
    }
}
#endif
